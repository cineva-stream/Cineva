import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../../player/data/models/provider_stream_models.dart';
import '../../../player/data/services/provider_loader_service.dart';
import '../../../player/data/services/scraper_api_service.dart';
import '../../../player/data/services/smart_stream_service.dart';
import '../../../player/data/services/subtitle_service.dart';
import '../../../player/data/services/vixsrc_stream_service.dart';
import 'download_speed_meter.dart';
import 'exact_stream_size_estimator.dart';
import 'hls_url_resolver.dart';
import 'offline_mp4_builder.dart';
import 'offline_ts_indexer.dart';
import 'ts_segment_utils.dart';

class ResolutionOption {
  final String label; // '1080p', '720p', '480p', '360p'
  final String title; // 'Full HD (1080p)'
  final String description; // 'Kualitas terbaik & jernih'
  final int estimatedSizeBytes;
  final String formattedSize; // '1.42 GB' (exact) or '~1.8 GB' (fallback)
  final bool isExactSize;
  final String streamUrl;
  final String masterPlaylistUrl;
  final Map<String, String>? headers;
  final List<SubtitleInfo> streamSubtitles;

  const ResolutionOption({
    required this.label,
    required this.title,
    required this.description,
    required this.estimatedSizeBytes,
    required this.formattedSize,
    this.isExactSize = false,
    required this.streamUrl,
    this.masterPlaylistUrl = '',
    this.headers,
    this.streamSubtitles = const [],
  });
}

/// Metadata emitted when [VideoDownloadService] automatically switches from a
/// failing primary server (e.g. HTTP 500 edge) to a healthy backup provider,
/// allowing [DownloadNotifier] to immediately re-download synced subtitles that
/// match the backup server's video timing.
class DownloadFailoverSourceInfo {
  final String providerName;
  final String masterPlaylistUrl;
  final List<SubtitleInfo> streamSubtitles;

  const DownloadFailoverSourceInfo({
    required this.providerName,
    required this.masterPlaylistUrl,
    this.streamSubtitles = const [],
  });
}

class _HlsVariantInfo {
  final String url;
  final int? width;
  final int? height;
  final int? bandwidth;
  final String? audioGroupId;

  const _HlsVariantInfo({
    required this.url,
    this.width,
    this.height,
    this.bandwidth,
    this.audioGroupId,
  });
}

class _HlsAudioRendition {
  final String groupId;
  final String name;
  final String? language;
  final bool isDefault;
  final String url;

  const _HlsAudioRendition({
    required this.groupId,
    required this.name,
    this.language,
    required this.isDefault,
    required this.url,
  });
}

class _HlsMasterPlaylist {
  final String baseUrl;
  final List<_HlsVariantInfo> variants;
  final List<_HlsAudioRendition> audioRenditions;

  const _HlsMasterPlaylist({
    required this.baseUrl,
    required this.variants,
    required this.audioRenditions,
  });

  bool get isMaster => variants.isNotEmpty;

  static _HlsMasterPlaylist parse(String content, String masterUrl) {
    final lines = content.split(RegExp(r'\r?\n'));
    final variants = <_HlsVariantInfo>[];
    final audioRenditions = <_HlsAudioRendition>[];

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;

      if (line.startsWith('#EXT-X-MEDIA:') && line.contains('TYPE=AUDIO')) {
        final uriMatch = RegExp(r'URI="([^"]+)"').firstMatch(line);
        if (uriMatch == null) continue;
        final rawUri = uriMatch.group(1)!.trim();
        if (rawUri.isEmpty) continue;

        final groupMatch = RegExp(r'GROUP-ID="([^"]+)"').firstMatch(line);
        final nameMatch = RegExp(r'NAME="([^"]+)"').firstMatch(line);
        final langMatch = RegExp(r'LANGUAGE="([^"]+)"').firstMatch(line);
        final isDefault = line.contains('DEFAULT=YES');

        audioRenditions.add(
          _HlsAudioRendition(
            groupId: groupMatch?.group(1) ?? 'audio',
            name: nameMatch?.group(1) ?? 'Audio',
            language: langMatch?.group(1),
            isDefault: isDefault,
            url: HlsUrlResolver.resolve(rawUri, masterUrl),
          ),
        );
      } else if (line.startsWith('#EXT-X-STREAM-INF:')) {
        int? width;
        int? height;
        final resMatch = RegExp(r'RESOLUTION=(\d+)x(\d+)').firstMatch(line);
        if (resMatch != null) {
          width = int.tryParse(resMatch.group(1)!);
          height = int.tryParse(resMatch.group(2)!);
        } else {
          final nameHeightMatch = RegExp(
            r'(?:NAME|VIDEO)="?(\d{3,4})p?"?',
            caseSensitive: false,
          ).firstMatch(line);
          if (nameHeightMatch != null) {
            height = int.tryParse(nameHeightMatch.group(1)!);
          }
        }

        final avgBwMatch = RegExp(r'AVERAGE-BANDWIDTH=(\d+)').firstMatch(line);
        final maxBwMatch = RegExp(r'(?:^|,)BANDWIDTH=(\d+)').firstMatch(line);
        final bandwidth = avgBwMatch != null
            ? int.tryParse(avgBwMatch.group(1)!)
            : (maxBwMatch != null ? int.tryParse(maxBwMatch.group(1)!) : null);

        final audioMatch = RegExp(r'AUDIO="([^"]+)"').firstMatch(line);
        final audioGroupId = audioMatch?.group(1);

        // Find the next non-empty, non-comment URI line
        String? variantUri;
        for (int j = i + 1; j < lines.length; j++) {
          final candidate = lines[j].trim();
          if (candidate.isEmpty) continue;
          if (candidate.startsWith('#')) {
            if (candidate.startsWith('#EXT-X-STREAM-INF:')) break;
            continue;
          }
          variantUri = candidate;
          i = j;
          break;
        }

        if (variantUri != null && variantUri.isNotEmpty) {
          variants.add(
            _HlsVariantInfo(
              url: HlsUrlResolver.resolve(variantUri, masterUrl),
              width: width,
              height: height,
              bandwidth: bandwidth,
              audioGroupId: audioGroupId,
            ),
          );
        }
      }
    }

    return _HlsMasterPlaylist(
      baseUrl: masterUrl,
      variants: variants,
      audioRenditions: audioRenditions,
    );
  }

  /// Selects the variant that best matches [qualityLabel] (e.g. '1080p', '720p', '480p', '360p').
  /// Ported from `VideoUtils.preferredVideoSource` & `DownloadSourceResolver.kt` in FlixQuest.
  _HlsVariantInfo? selectVariantForQuality(String? qualityLabel) {
    if (variants.isEmpty) return null;
    if (variants.length == 1) return variants.first;

    final targetHeight = _parseQualityHeight(qualityLabel);

    // Sort variants from highest quality to lowest
    final sorted = List<_HlsVariantInfo>.from(variants)
      ..sort((a, b) {
        final hCmp = (b.height ?? 0).compareTo(a.height ?? 0);
        if (hCmp != 0) return hCmp;
        return (b.bandwidth ?? 0).compareTo(a.bandwidth ?? 0);
      });

    if (targetHeight == null) {
      return sorted.first;
    }

    final withHeight = sorted.where((v) => (v.height ?? 0) > 0).toList();
    if (withHeight.isNotEmpty) {
      // 1. Exact height match
      for (final v in withHeight) {
        if (v.height == targetHeight) return v;
      }
      // 2. Highest variant whose height is <= targetHeight
      for (final v in withHeight) {
        if (v.height! <= targetHeight) return v;
      }
      // 3. Closest height overall (e.g., if user picked 360p and lowest is 480p)
      _HlsVariantInfo closest = withHeight.last;
      int bestDiff = (closest.height! - targetHeight).abs();
      for (final v in withHeight) {
        final diff = (v.height! - targetHeight).abs();
        if (diff < bestDiff) {
          bestDiff = diff;
          closest = v;
        }
      }
      return closest;
    }

    // Fallback when variants only declare BANDWIDTH without RESOLUTION
    switch (targetHeight) {
      case 1080:
        return sorted.first;
      case 720:
        return sorted[(sorted.length * 0.35).floor().clamp(0, sorted.length - 1)];
      case 480:
        return sorted[(sorted.length * 0.65).floor().clamp(0, sorted.length - 1)];
      case 360:
        return sorted.last;
      default:
        return sorted.first;
    }
  }

  _HlsAudioRendition? selectAudioForVariant(_HlsVariantInfo? variant) {
    if (audioRenditions.isEmpty) return null;
    final group = variant?.audioGroupId;
    final candidates = (group != null && group.isNotEmpty)
        ? audioRenditions.where((a) => a.groupId == group).toList()
        : audioRenditions;
    final pool = candidates.isNotEmpty ? candidates : audioRenditions;

    for (final a in pool) {
      if (a.isDefault) return a;
    }
    for (final a in pool) {
      final lang = (a.language ?? '').toLowerCase();
      if (lang.startsWith('en') || lang.startsWith('id')) return a;
    }
    return pool.first;
  }

  static int? _parseQualityHeight(String? label) {
    if (label == null || label.isEmpty) return null;
    final match = RegExp(r'(\d{3,4})').firstMatch(label);
    return match != null ? int.tryParse(match.group(1)!) : null;
  }
}

class _HlsInitMapInfo {
  final String url;
  final String fileName;
  final String? keyUrl;
  final String? ivHex;
  final String? byteRangeHeader;

  const _HlsInitMapInfo({
    required this.url,
    required this.fileName,
    this.keyUrl,
    this.ivHex,
    this.byteRangeHeader,
  });
}

class _HlsSegmentTask {
  final int index;
  final int sequenceNumber;
  final bool isAudio;
  String url;
  final double duration;
  final String fileName;
  String? keyUrl;
  String? ivHex;
  final String? byteRangeHeader;
  final bool hasDiscontinuity;

  _HlsSegmentTask({
    required this.index,
    required this.sequenceNumber,
    required this.isAudio,
    required this.url,
    required this.duration,
    required this.fileName,
    this.keyUrl,
    this.ivHex,
    this.byteRangeHeader,
    this.hasDiscontinuity = false,
  });
}

class _ParsedMediaPlaylist {
  final String finalPlaylistUrl;
  final List<_HlsSegmentTask> tasks;
  final _HlsInitMapInfo? initMap;
  final double totalDurationSeconds;

  const _ParsedMediaPlaylist({
    required this.finalPlaylistUrl,
    required this.tasks,
    this.initMap,
    required this.totalDurationSeconds,
  });
}

/// Progressively appends completed segments (0, 1, 2, ...) in strict sequence to a single
/// target container (e.g., `video.ts`, `audio.ts`, or `video.mp4` for single-track fMP4)
/// in the background while network workers are still downloading remaining segments.
///
/// Because segments are appended while their bytes are still hot in the OS page cache
/// and network I/O is the bottleneck, 99%+ of segment concatenation finishes BEFORE
/// the download reaches 100%, reducing "Finalizing" concatenation wait time to ~0ms.
class _ProgressiveTrackAssembler {
  final Directory targetDir;
  final File? initFile;
  final List<_HlsSegmentTask> tasks;
  final File finalOutputFile;
  final bool Function() shouldStop;

  late final List<bool> _ready = List<bool>.filled(tasks.length, false);
  final Map<int, List<int>> _inMemorySegments = <int, List<int>>{};
  late final File _buildingFile = File('${finalOutputFile.path}.building');
  late final File _assembledMarkerFile = File('${finalOutputFile.path}.assembled');
  final Uint8List _buffer = Uint8List(1024 * 1024); // 1 MB reusable buffer
  RandomAccessFile? _outRaf;
  int _nextIndex = 0;
  int _totalBytesWritten = 0;
  int _initByteLength = 0;
  final List<({int offset, int length, double duration, bool hasDiscontinuity})>
      _assembledRanges = [];
  bool _pumping = false;
  bool _initWritten = false;
  bool _failed = false;
  bool _isFinalizedComplete = false;
  Completer<void>? _idleCompleter;

  int get initByteLength => _initByteLength;
  List<({int offset, int length, double duration, bool hasDiscontinuity})>
      get assembledRanges => List.unmodifiable(_assembledRanges);
  bool get isComplete =>
      _isFinalizedComplete && _assembledRanges.length == tasks.length;

  static const int _maxInMemoryWindow = 32;

  _ProgressiveTrackAssembler({
    required this.targetDir,
    required this.initFile,
    required this.tasks,
    required this.finalOutputFile,
    required this.shouldStop,
  });

  void markSegmentReady(int index, {List<int>? bytes}) {
    if (_failed || index < 0 || index >= tasks.length) return;
    if (bytes != null &&
        index >= _nextIndex &&
        (index - _nextIndex) <= _maxInMemoryWindow) {
      _inMemorySegments[index] = bytes;
    }
    _ready[index] = true;
    _pump();
  }

  void _pump() {
    if (_pumping || _failed || shouldStop()) return;
    if (_nextIndex >= tasks.length || !_ready[_nextIndex]) return;

    _pumping = true;
    _idleCompleter ??= Completer<void>();

    Future<void>(() async {
      try {
        while (!shouldStop() &&
            !_failed &&
            _nextIndex < tasks.length &&
            _ready[_nextIndex]) {
          if (_outRaf == null) {
            if (await _buildingFile.exists()) {
              await _buildingFile.delete();
            }
            _outRaf = await _buildingFile.open(mode: FileMode.write);
            _totalBytesWritten = 0;
            if (!_initWritten && initFile != null && await initFile!.exists()) {
              final initStart = _totalBytesWritten;
              await _appendFileToOut(initFile!);
              _initByteLength = _totalBytesWritten - initStart;
              _initWritten = true;
            }
          }
          final segStart = _totalBytesWritten;
          final task = tasks[_nextIndex];
          final memBytes = _inMemorySegments.remove(_nextIndex);
          if (memBytes != null) {
            await _outRaf!.writeFrom(memBytes);
            _totalBytesWritten += memBytes.length;
          } else {
            final segFile = File('${targetDir.path}/${task.fileName}');
            await _appendFileToOut(segFile);
          }
          _assembledRanges.add((
            offset: segStart,
            length: _totalBytesWritten - segStart,
            duration: task.duration,
            hasDiscontinuity: task.hasDiscontinuity,
          ));
          _nextIndex++;
        }
      } catch (e) {
        _failed = true;
        _inMemorySegments.clear();
        debugPrint('[ProgressiveTrackAssembler] Background append note: $e');
      } finally {
        _pumping = false;
        final c = _idleCompleter;
        _idleCompleter = null;
        if (c != null && !c.isCompleted) {
          c.complete();
        }
      }
    });
  }

  Future<void> _appendFileToOut(File input) async {
    RandomAccessFile? inRaf;
    try {
      inRaf = await input.open(mode: FileMode.read);
      while (true) {
        final read = await inRaf.readInto(_buffer);
        if (read <= 0) break;
        await _outRaf!.writeFrom(_buffer, 0, read);
        _totalBytesWritten += read;
      }
    } finally {
      try {
        await inRaf?.close();
      } catch (_) {}
    }
  }

  Future<void> finalizeOrCleanup({required bool success}) async {
    while (_idleCompleter != null) {
      await _idleCompleter!.future;
    }

    if (success && !_failed && !shouldStop() && tasks.isNotEmpty) {
      // Drain any remaining ready segments synchronously before closing
      try {
        while (_nextIndex < tasks.length && _ready[_nextIndex]) {
          if (_outRaf == null) {
            if (await _buildingFile.exists()) {
              await _buildingFile.delete();
            }
            _outRaf = await _buildingFile.open(mode: FileMode.write);
            _totalBytesWritten = 0;
            if (!_initWritten && initFile != null && await initFile!.exists()) {
              final initStart = _totalBytesWritten;
              await _appendFileToOut(initFile!);
              _initByteLength = _totalBytesWritten - initStart;
              _initWritten = true;
            }
          }
          final segStart = _totalBytesWritten;
          final task = tasks[_nextIndex];
          final memBytes = _inMemorySegments.remove(_nextIndex);
          if (memBytes != null) {
            await _outRaf!.writeFrom(memBytes);
            _totalBytesWritten += memBytes.length;
          } else {
            final segFile = File('${targetDir.path}/${task.fileName}');
            await _appendFileToOut(segFile);
          }
          _assembledRanges.add((
            offset: segStart,
            length: _totalBytesWritten - segStart,
            duration: task.duration,
            hasDiscontinuity: task.hasDiscontinuity,
          ));
          _nextIndex++;
        }
        if (_outRaf != null) {
          await _outRaf!.flush();
          await _outRaf!.close();
          _outRaf = null;
        }
        _inMemorySegments.clear();
        if (_nextIndex == tasks.length && await _buildingFile.exists()) {
          if (await finalOutputFile.exists()) {
            await finalOutputFile.delete();
          }
          await _buildingFile.rename(finalOutputFile.path);
          _isFinalizedComplete = true;
          final expectedParts = tasks.length + (initFile != null ? 1 : 0);
          try {
            await _assembledMarkerFile.writeAsString(
              '$expectedParts:$_totalBytesWritten',
            );
          } catch (_) {}
          return;
        }
      } catch (e) {
        debugPrint('[ProgressiveTrackAssembler] Finalize note: $e');
      }
    }

    _inMemorySegments.clear();
    try {
      await _outRaf?.close();
    } catch (_) {}
    _outRaf = null;
    try {
      if (await _buildingFile.exists()) {
        await _buildingFile.delete();
      }
    } catch (_) {}
  }
}

class _IsolateDownloadConfig {
  final SendPort mainSendPort;
  final String streamUrl;
  final String masterPlaylistUrl;
  final Map<String, String>? headers;
  final String targetFilePath;
  final int estimatedSizeBytes;
  final String? preferredQuality;
  final int? tmdbId;
  final String? imdbId;
  final int? season;
  final int? episode;

  const _IsolateDownloadConfig({
    required this.mainSendPort,
    required this.streamUrl,
    required this.masterPlaylistUrl,
    required this.headers,
    required this.targetFilePath,
    required this.estimatedSizeBytes,
    required this.preferredQuality,
    required this.tmdbId,
    required this.imdbId,
    required this.season,
    required this.episode,
  });
}

Future<void> _downloadIsolateEntryPoint(_IsolateDownloadConfig config) async {
  final commandPort = ReceivePort();
  config.mainSendPort.send(commandPort.sendPort);

  final cancelToken = CancelToken();
  final sub = commandPort.listen((message) {
    if (message == 'cancel' && !cancelToken.isCancelled) {
      cancelToken.cancel('Cancelled by main isolate');
    }
  });

  final service = VideoDownloadService(useBackgroundIsolate: false);
  try {
    await service._downloadStreamInternal(
      streamUrl: config.streamUrl,
      masterPlaylistUrl: config.masterPlaylistUrl,
      headers: config.headers,
      targetFilePath: config.targetFilePath,
      estimatedSizeBytes: config.estimatedSizeBytes,
      preferredQuality: config.preferredQuality,
      tmdbId: config.tmdbId,
      imdbId: config.imdbId,
      season: config.season,
      episode: config.episode,
      cancelToken: cancelToken,
      onProgress: ({
        required int downloadedBytes,
        required int totalBytes,
        required double progress,
        required String speed,
      }) {
        config.mainSendPort.send(<String, Object>{
          'type': 'progress',
          'downloadedBytes': downloadedBytes,
          'totalBytes': totalBytes,
          'progress': progress,
          'speed': speed,
        });
      },
      onFailoverSourceSelected: (info) {
        config.mainSendPort.send(<String, Object>{
          'type': 'failover_source',
          'providerName': info.providerName,
          'masterPlaylistUrl': info.masterPlaylistUrl,
          'subtitles': info.streamSubtitles
              .map(
                (s) => <String, Object>{
                  'id': s.id,
                  'language': s.language,
                  'languageName': s.languageName,
                  'fileName': s.fileName,
                  'downloadCount': s.downloadCount,
                  'downloadUrl': s.downloadUrl ?? '',
                },
              )
              .toList(),
        });
      },
    );
    config.mainSendPort.send(const <String, Object>{'type': 'done'});
  } catch (e) {
    final isCancelled = cancelToken.isCancelled ||
        (e is DioException && e.type == DioExceptionType.cancel);
    config.mainSendPort.send(<String, Object>{
      'type': 'error',
      'cancelled': isCancelled,
      'message': e.toString(),
    });
  } finally {
    await sub.cancel();
    commandPort.close();
  }
}

/// Service that handles high-speed multi-connection downloading of video streams to local storage.
/// Supports seamless decryption of AES-128 HLS streams, disguised segment unwrapping
/// (WebP EXIF, PNG IEND, PNG TIKTIKPX + Gzip, TIKTIKRAW/TIKTIKTSGZ), and dual video & audio tracks.
class VideoDownloadService {
  final Dio _dio;
  final ProviderLoaderService _providerLoader;
  final ScraperApiService _scraperApi;
  final bool _useBackgroundIsolate;

  VideoDownloadService({
    Dio? dio,
    ProviderLoaderService? providerLoader,
    ScraperApiService? scraperApi,
    bool? useBackgroundIsolate,
  })  : _useBackgroundIsolate = useBackgroundIsolate ??
            (dio == null && providerLoader == null && scraperApi == null),
        _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 45),
                headers: {
                  'User-Agent':
                      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36',
                  'accept': '*/*',
                  // NOTE: do not advertise `br`: dart:io can only inflate gzip, so a
                  // brotli-compressed segment would be saved verbatim and become garbage.
                  // dart:io adds `Accept-Encoding: gzip` (and inflates it) on its own.
                },
              ),
            ),
        _providerLoader = providerLoader ?? ProviderLoaderService(),
        _scraperApi = scraperApi ?? ScraperApiService() {
    try {
      final adapter = _dio.httpClientAdapter;
      if (adapter is IOHttpClientAdapter) {
        adapter.createHttpClient = () {
          final client = HttpClient();
          client.maxConnectionsPerHost = 32;
          client.idleTimeout = const Duration(seconds: 45);
          client.connectionTimeout = const Duration(seconds: 12);
          return client;
        };
      }
    } catch (_) {}
  }

  /// Gets the standard download directory on the device:
  /// Sandboxed app-internal offline download directory:
  /// {ApplicationDocumentsDirectory}/offline_media (YouTube/Netflix style)
  static Future<Directory> getDownloadDirectory() async {
    final docs = await getApplicationDocumentsDirectory();
    final offlineDir = Directory('${docs.path}/offline_media');
    if (!await offlineDir.exists()) {
      await offlineDir.create(recursive: true);
    }
    final noMedia = File('${offlineDir.path}/.nomedia');
    if (!await noMedia.exists()) {
      await noMedia.writeAsString('');
    }
    return offlineDir;
  }

  /// Seamlessly migrates/repairs legacy or corrupted offline bundles in [dir].
  /// Renames any .cdat chunks to .ts, heals direct MP4s saved as master.m3u8,
  /// and fixes playlist references so existing downloads immediately become playable.
  static Future<void> repairOfflineDirectoryIfNeeded(Directory dir) async {
    try {
      if (!await dir.exists()) return;

      // 0. Fast-path: if validated video.mp4 already exists, only ensure .nomedia and return
      final masterM3u8 = File('${dir.path}/master.m3u8');
      final mp4File = File('${dir.path}/${OfflineMp4Builder.mp4Name}');
      if (await mp4File.exists() && (await mp4File.length()) > 50000) {
        final noMedia = File('${dir.path}/.nomedia');
        if (!await noMedia.exists()) {
          await noMedia.writeAsString('');
        }
        return;
      }

      // Check if a direct MP4 was previously saved under master.m3u8 by mistake
      if (await masterM3u8.exists() && !await mp4File.exists()) {
        final len = await masterM3u8.length();
        if (len > 512 * 1024) {
          try {
            final headerBytes = await masterM3u8.openRead(0, 16).first;
            if (TsSegmentUtils.isFmp4Segment(headerBytes)) {
              debugPrint(
                '[VideoDownloadService] Healing direct MP4 saved as master.m3u8 in ${dir.path}',
              );
              await masterM3u8.rename(mp4File.path);
              return;
            }
          } catch (_) {}
        }
      }

      // 1. Check if there are any .cdat files
      final cdatFiles = <File>[];
      await for (final entity in dir.list()) {
        if (entity is File && entity.path.toLowerCase().endsWith('.cdat')) {
          cdatFiles.add(entity);
        }
      }

      // 2. Rename .cdat to .ts
      if (cdatFiles.isNotEmpty) {
        debugPrint(
          '[VideoDownloadService] Auto-repairing ${cdatFiles.length} .cdat segments in ${dir.path}...',
        );
        for (final file in cdatFiles) {
          final newPath = '${file.path.substring(0, file.path.length - 5)}.ts';
          try {
            await file.rename(newPath);
          } catch (_) {
            try {
              await file.copy(newPath);
              await file.delete();
            } catch (_) {}
          }
        }
      }

      // 3. Ensure playlists reference .ts instead of .cdat and .cineva, and create .m3u8 versions
      final pairs = [
        ['video.cineva', 'video.m3u8'],
        ['audio.cineva', 'audio.m3u8'],
        ['master.cineva', 'master.m3u8'],
      ];
      for (final pair in pairs) {
        final cinevaFile = File('${dir.path}/${pair[0]}');
        final m3u8File = File('${dir.path}/${pair[1]}');

        String? content;
        if (await m3u8File.exists()) {
          content = await m3u8File.readAsString();
        } else if (await cinevaFile.exists()) {
          content = await cinevaFile.readAsString();
        }

        if (content != null) {
          final fixed = content
              .replaceAll('.cdat', '.ts')
              .replaceAll('video.cineva', 'video.m3u8')
              .replaceAll('audio.cineva', 'audio.m3u8');
          await m3u8File.writeAsString(fixed);
          if (await cinevaFile.exists()) {
            await cinevaFile.writeAsString(fixed);
          }
        }
      }

      // 4. Ensure master.m3u8 exists if video.m3u8 exists
      final videoM3u8 = File('${dir.path}/video.m3u8');
      final audioM3u8 = File('${dir.path}/audio.m3u8');

      if (await videoM3u8.exists() && !await masterM3u8.exists()) {
        final hasAudio = await audioM3u8.exists();
        final sb = StringBuffer()
          ..writeln('#EXTM3U')
          ..writeln('#EXT-X-VERSION:3')
          ..writeln('#EXT-X-INDEPENDENT-SEGMENTS');
        if (hasAudio) {
          sb.writeln(
            '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="Audio",DEFAULT=YES,AUTOSELECT=YES,URI="audio.m3u8"',
          );
          sb.writeln('#EXT-X-STREAM-INF:BANDWIDTH=3000000,AUDIO="audio"');
        } else {
          sb.writeln('#EXT-X-STREAM-INF:BANDWIDTH=3000000');
        }
        sb.writeln('video.m3u8');
        await masterM3u8.writeAsString(sb.toString());
      }

      // 5. If video.ts exists and is valid, ensure HLS manifests exist (preserving any
      //    exact RFC 8216 #EXT-X-BYTERANGE playlist!) and clean up leftover raw segments.
      final videoTs = File('${dir.path}/video.ts');
      final audioTs = File('${dir.path}/audio.ts');
      if (await videoTs.exists() && (await videoTs.length()) > 50000) {
        if (await isStoredSegmentUsable(videoTs, allowRawAudio: false)) {
          final hasAudio =
              await audioTs.exists() && (await audioTs.length()) > 1000;
          final alreadyHasByteRange =
              await OfflineMp4Builder.hasByteRangePlaylist(dir);
          if (!alreadyHasByteRange) {
            // Upgrade already-downloaded legacy `video.ts` (+ `audio.ts`) into
            // an exact RFC 8216 `#EXT-X-BYTERANGE` VOD playlist in a single
            // streaming isolate pass so libmpv plays it through the unified
            // single-demuxer HLS path (eliminating 30s/60s video resets to 00:00!).
            final upgraded =
                await OfflineTsIndexer.ensureByteRangeIndexForDirectory(dir);
            if (!upgraded) {
              await videoM3u8.writeAsString(
                '#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:7200\n#EXTINF:7200.0,\nvideo.ts\n#EXT-X-ENDLIST\n',
              );
              if (hasAudio) {
                await audioM3u8.writeAsString(
                  '#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:7200\n#EXTINF:7200.0,\naudio.ts\n#EXT-X-ENDLIST\n',
                );
              }
              final sb = StringBuffer()
                ..writeln('#EXTM3U')
                ..writeln('#EXT-X-VERSION:3')
                ..writeln('#EXT-X-INDEPENDENT-SEGMENTS');
              if (hasAudio) {
                sb.writeln(
                  '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="Audio",DEFAULT=YES,AUTOSELECT=YES,URI="audio.m3u8"',
                );
                sb.writeln('#EXT-X-STREAM-INF:BANDWIDTH=3000000,AUDIO="audio"');
              } else {
                sb.writeln('#EXT-X-STREAM-INF:BANDWIDTH=3000000');
              }
              sb.writeln('video.m3u8');
              await masterM3u8.writeAsString(sb.toString());
            }
          } else if (!await masterM3u8.exists()) {
            await OfflineMp4Builder.writeByteRangeMasterManifest(
              dir: dir,
              hasAudio: hasAudio,
            );
          }

          final leftoverSegments = <File>[
            ...(await OfflineMp4Builder.listSegments(dir, 'v_')),
            ...(await OfflineMp4Builder.listSegments(dir, 'a_')),
          ];
          if (leftoverSegments.isNotEmpty) {
            unawaited(OfflineMp4Builder.deleteFilesFast(leftoverSegments));
          }
        }
      }

      // 6. Ensure .nomedia exists to protect private sandbox
      final noMedia = File('${dir.path}/.nomedia');
      if (!await noMedia.exists()) {
        await noMedia.writeAsString('');
      }
    } catch (e) {
      debugPrint('[VideoDownloadService] repairOfflineDirectory error: $e');
    }
  }

  /// Identifies "the same download" across pause/resume so partially downloaded
  /// segments are only re-used when they belong to the very same stream.
  @visibleForTesting
  static String buildDownloadSignature({
    required String? quality,
    required int videoSegments,
    required int audioSegments,
    required double videoSeconds,
    required bool hasInit,
  }) {
    return 'v2|${quality ?? 'auto'}|v$videoSegments|a$audioSegments|'
        '${videoSeconds.round()}|${hasInit ? 'fmp4' : 'ts'}';
  }

  static final RegExp _workFilePattern = RegExp(
    r'^(?:[va]_\d+\.(?:ts|m4s|cdat)(?:\.part)?|init_[va]\.mp4|video\.ts(?:\.building|\.assembled)?|audio\.ts(?:\.building|\.assembled)?|video\.mp4(?:\.building|\.assembled)?)$',
  );

  /// Prepares [dir] before segments are downloaded.
  ///
  /// * Always removes previous build artifacts (`video.mp4`, `video.ts`, `audio.ts`,
  ///   `.mux_failed`) because they are regenerated once the download finishes.
  /// * Keeps already downloaded segments only if they were created by this exact
  ///   download (matching `.dl_state` [signature]). Segments with a different or
  ///   missing signature (older app builds, another quality, a failed attempt) are
  ///   deleted so they can never be mixed into the new file.
  @visibleForTesting
  static Future<void> prepareDownloadWorkspace(
    Directory dir, {
    required String signature,
  }) async {
    try {
      await dir.create(recursive: true);
      final stateFile = File('${dir.path}/.dl_state');
      String? previous;
      try {
        if (await stateFile.exists()) previous = (await stateFile.readAsString()).trim();
      } catch (_) {}
      final sameDownload = previous == signature;

      const artifacts = {
        'video.mp4',
        'video.mp4.building',
        'video.mp4.assembled',
        'video.ts',
        'video.ts.building',
        'video.ts.assembled',
        'audio.ts',
        'audio.ts.building',
        'audio.ts.assembled',
      };
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = entity.path.split(RegExp(r'[\\/]')).last;
        if (!_workFilePattern.hasMatch(name)) continue;
        final isArtifact = artifacts.contains(name);
        final isPartial = name.endsWith('.part');
        if (isArtifact || isPartial || !sameDownload) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }

      if (!sameDownload) {
        // Old playlists reference old segments; they are rewritten on completion.
        for (final stale in const [
          'master.m3u8',
          'master.cineva',
          'video.m3u8',
          'video.cineva',
          'audio.m3u8',
          'audio.cineva',
          'cineva_package.json',
        ]) {
          try {
            final f = File('${dir.path}/$stale');
            if (await f.exists()) await f.delete();
          } catch (_) {}
        }
      }

      try {
        final marker = File('${dir.path}/.mux_failed');
        if (await marker.exists()) await marker.delete();
      } catch (_) {}

      await stateFile.writeAsString(signature);
    } catch (e) {
      debugPrint('[VideoDownloadService] prepareDownloadWorkspace note: $e');
    }
  }

  /// True when [file] looks like a complete, genuine media segment (MPEG-TS packets
  /// or fMP4 boxes) rather than leftover garbage. Used to decide whether a segment
  /// found on disk can be re-used when resuming.
  @visibleForTesting
  static Future<bool> isStoredSegmentUsable(
    File file, {
    required bool allowRawAudio,
  }) async {
    RandomAccessFile? raf;
    try {
      final len = await file.length();
      if (len <= 512) return false;
      raf = await file.open();
      final head = await raf.read(TsSegmentUtils.tsPacketSize * 5);
      return TsSegmentUtils.isValidMediaSegment(
        head,
        allowRawAudio: allowRawAudio,
      );
    } catch (_) {
      return false;
    } finally {
      try {
        await raf?.close();
      } catch (_) {}
    }
  }

  /// Resolves stream and computes available resolutions and accurate estimated file sizes.
  Future<List<ResolutionOption>> resolveResolutionOptions({
    int? tmdbId,
    String? imdbId,
    int? season,
    int? episode,
    int runtimeMinutes = 100,
  }) async {
    final effectiveRuntime = runtimeMinutes > 15 ? runtimeMinutes : 90;
    double durationSeconds = (effectiveRuntime * 60).toDouble();

    int? resolvedTmdb = tmdbId;
    String? resolvedImdb = imdbId;
    if ((resolvedTmdb == null || resolvedTmdb == 0) &&
        resolvedImdb != null &&
        resolvedImdb.isNotEmpty) {
      try {
        final ids = await SmartStreamService.resolveIds(
          imdbId: resolvedImdb,
          isTv: season != null,
        );
        if (ids.tmdbId > 0) resolvedTmdb = ids.tmdbId;
      } catch (_) {}
    }

    String masterUrl = '';
    final qualityUrls = <String, String>{};
    final qualitySizes = <String, int>{};
    final qualityExactFlags = <String, bool>{};
    final qualitySizeTokens = <String, String>{};
    final discoveredSubtitles = <SubtitleInfo>[];
    Map<String, String>? streamHeaders;

    // 1. Try Direct VixSrc stream first and verify the playlist is reachable
    final vixResult = await VixSrcStreamService.resolveStream(
      tmdbId: resolvedTmdb,
      imdbId: resolvedImdb,
      season: season,
      episode: episode,
    );

    if (vixResult != null && vixResult.playlistUrl.isNotEmpty) {
      final candidateHeaders = ScraperApiService.inferVideoHeaders(
        vixResult.playlistUrl,
        VixSrcStreamService.headers,
      );
      final verified = await _inspectMasterPlaylistAndSizes(
        playlistUrl: vixResult.playlistUrl,
        headers: candidateHeaders,
        fallbackDurationSeconds: durationSeconds,
      );
      if (verified != null) {
        masterUrl = verified.finalUrl;
        streamHeaders = candidateHeaders;
        qualityUrls.addAll(vixResult.qualityUrls);
        qualityUrls.addAll(verified.qualityUrls);
        qualitySizes.addAll(verified.qualitySizes);
        qualityExactFlags.addAll(verified.qualityExactFlags);
        discoveredSubtitles.addAll(vixResult.subtitles);
        if (verified.actualDurationSeconds != null &&
            verified.actualDurationSeconds! > 60) {
          durationSeconds = verified.actualDurationSeconds!;
        }
      }
    }

    // 2. Multi-provider fallback if VixSrc has no reachable playlist
    if (masterUrl.isEmpty && resolvedTmdb != null && resolvedTmdb > 0) {
      try {
        debugPrint(
          '[VideoDownloadService] Falling back to multi-provider cluster for tmdbId=$resolvedTmdb...',
        );
        final selection = await _providerLoader.loadFirstSuccessful(
          tmdbId: resolvedTmdb,
          season: season,
          episode: episode,
        );
        if (selection != null && selection.result.hasPlayableStreams) {
          final links = selection.result.videoLinks!;
          final first = links.first;
          masterUrl = first.url ?? '';
          streamHeaders = ScraperApiService.inferVideoHeaders(
            masterUrl,
            first.headers ??
                (selection.provider.type == VideoProviderType.directVixSrc
                    ? VixSrcStreamService.headers
                    : null),
          );
          if (selection.result.subtitleLinks != null) {
            for (final sub in selection.result.subtitleLinks!) {
              discoveredSubtitles.add(sub.toSubtitleInfo());
            }
          }

          for (final RegularVideoLinks link in links) {
            final url = link.url;
            if (url == null || url.isEmpty) continue;
            final q = (link.quality ?? '').toLowerCase();
            String? key;
            if (q.contains('1080')) {
              key = '1080p';
            } else if (q.contains('720')) {
              key = '720p';
            } else if (q.contains('480')) {
              key = '480p';
            } else if (q.contains('360')) {
              key = '360p';
            }
            if (key != null) {
              qualityUrls[key] = url;
              if (link.sizeToken != null && link.sizeToken!.isNotEmpty) {
                qualitySizeTokens[key] = link.sizeToken!;
              }
            } else if (link.sizeToken != null &&
                link.sizeToken!.isNotEmpty &&
                !qualitySizeTokens.containsKey('Auto')) {
              qualitySizeTokens['Auto'] = link.sizeToken!;
            }
          }

          // Inspect master playlist if the provider returned an M3U8 or direct binary
          if (masterUrl.isNotEmpty) {
            final inspected = await _inspectMasterPlaylistAndSizes(
              playlistUrl: masterUrl,
              headers: streamHeaders,
              fallbackDurationSeconds: durationSeconds,
            );
            if (inspected != null) {
              masterUrl = inspected.finalUrl;
              for (final entry in inspected.qualityUrls.entries) {
                qualityUrls.putIfAbsent(entry.key, () => entry.value);
              }
              qualitySizes.addAll(inspected.qualitySizes);
              qualityExactFlags.addAll(inspected.qualityExactFlags);
              if (inspected.actualDurationSeconds != null &&
                  inspected.actualDurationSeconds! > 60) {
                durationSeconds = inspected.actualDurationSeconds!;
              }
            }
          }

          // Probe any distinct direct per-quality URLs that weren't covered by masterUrl
          final estimator = ExactStreamSizeEstimator(_dio);
          final distinctUnmeasured = <String, List<String>>{};
          for (final entry in qualityUrls.entries) {
            if (qualityExactFlags[entry.key] == true) continue;
            if (entry.value.isEmpty || entry.value == masterUrl) continue;
            distinctUnmeasured.putIfAbsent(entry.value, () => []).add(entry.key);
          }
          if (distinctUnmeasured.isNotEmpty) {
            await Future.wait(
              distinctUnmeasured.entries.map((entry) async {
                final url = entry.key;
                final labels = entry.value;
                final lower = url.toLowerCase();
                final hdrs =
                    ScraperApiService.inferVideoHeaders(url, streamHeaders);
                if (lower.contains('.m3u8') || lower.contains('/playlist/')) {
                  final est = await estimator
                      .estimateMediaPlaylistBytes(
                        playlistUrl: url,
                        headers: hdrs,
                      )
                      .timeout(const Duration(seconds: 6), onTimeout: () => null);
                  if (est != null && est.bytes > 0) {
                    for (final lbl in labels) {
                      qualitySizes[lbl] = est.bytes;
                      qualityExactFlags[lbl] = est.isExact;
                    }
                  }
                } else {
                  final exactBytes = await estimator.probeExactResourceBytes(
                    url,
                    headers: hdrs,
                  );
                  if (exactBytes != null && exactBytes > 1024 * 1024) {
                    for (final lbl in labels) {
                      qualitySizes[lbl] = exactBytes;
                      qualityExactFlags[lbl] = true;
                    }
                  }
                }
              }),
            );
          }

          // Resolve any sizeTokens from Scraper API v2 (/api/v2/stream-size) as fallback
          if (qualitySizeTokens.isNotEmpty) {
            await Future.wait(
              qualitySizeTokens.entries.map((entry) async {
                final est = await _scraperApi
                    .estimateStreamSize(entry.value)
                    .timeout(const Duration(seconds: 6), onTimeout: () => null);
                if (est != null && est > 0) {
                  if (entry.key == 'Auto') {
                    qualitySizes.putIfAbsent('1080p', () => est);
                    qualitySizes.putIfAbsent('720p', () => (est * 0.55).round());
                    qualitySizes.putIfAbsent('480p', () => (est * 0.30).round());
                    qualitySizes.putIfAbsent('360p', () => (est * 0.18).round());
                  } else if (qualityExactFlags[entry.key] != true) {
                    qualitySizes[entry.key] = est;
                  }
                }
              }),
            );
          }

          debugPrint(
            '[VideoDownloadService] Resolved download from provider: ${selection.provider.displayName} (${links.length} sources)',
          );
        }
      } catch (e) {
        debugPrint('[VideoDownloadService] Multi-provider fallback error: $e');
      }
    }

    if (masterUrl.isEmpty && qualityUrls.isEmpty) {
      return [];
    }

    int calcSize(int bitrateBps) =>
        ((bitrateBps / 8) * durationSeconds).round();

    final size1080 = qualitySizes['1080p'] ?? calcSize(2600000);
    final size720 = qualitySizes['720p'] ?? calcSize(1300000);
    final size480 = qualitySizes['480p'] ?? calcSize(650000);
    final size360 = qualitySizes['360p'] ?? calcSize(380000);

    final exact1080 = qualityExactFlags['1080p'] ?? false;
    final exact720 = qualityExactFlags['720p'] ?? false;
    final exact480 = qualityExactFlags['480p'] ?? false;
    final exact360 = qualityExactFlags['360p'] ?? false;

    return [
      ResolutionOption(
        label: '1080p',
        title: '1080p Full HD',
        description: 'Kualitas terbaik, gambar sangat jernih & tajam',
        estimatedSizeBytes: size1080,
        formattedSize: ExactStreamSizeEstimator.formatBytes(
          size1080,
          isExact: exact1080,
        ),
        isExactSize: exact1080,
        streamUrl: qualityUrls['1080p'] ?? masterUrl,
        masterPlaylistUrl: masterUrl,
        headers: streamHeaders,
        streamSubtitles: discoveredSubtitles,
      ),
      ResolutionOption(
        label: '720p',
        title: '720p HD',
        description: 'Rekomendasi terbaik, seimbang tajam & hemat memori',
        estimatedSizeBytes: size720,
        formattedSize: ExactStreamSizeEstimator.formatBytes(
          size720,
          isExact: exact720,
        ),
        isExactSize: exact720,
        streamUrl: qualityUrls['720p'] ?? masterUrl,
        masterPlaylistUrl: masterUrl,
        headers: streamHeaders,
        streamSubtitles: discoveredSubtitles,
      ),
      ResolutionOption(
        label: '480p',
        title: '480p SD',
        description: 'Super hemat kuota & ruang penyimpanan',
        estimatedSizeBytes: size480,
        formattedSize: ExactStreamSizeEstimator.formatBytes(
          size480,
          isExact: exact480,
        ),
        isExactSize: exact480,
        streamUrl: qualityUrls['480p'] ?? masterUrl,
        masterPlaylistUrl: masterUrl,
        headers: streamHeaders,
        streamSubtitles: discoveredSubtitles,
      ),
      ResolutionOption(
        label: '360p',
        title: '360p Hemat',
        description: 'Paling hemat kuota dan proses unduh tercepat',
        estimatedSizeBytes: size360,
        formattedSize: ExactStreamSizeEstimator.formatBytes(
          size360,
          isExact: exact360,
        ),
        isExactSize: exact360,
        streamUrl: qualityUrls['360p'] ?? masterUrl,
        masterPlaylistUrl: masterUrl,
        headers: streamHeaders,
        streamSubtitles: discoveredSubtitles,
      ),
    ];
  }

  /// Inspects an HLS playlist URL (or direct MP4) to extract per-resolution
  /// variant URLs and 99%–100% accurate real byte sizes via [ExactStreamSizeEstimator].
  Future<
      ({
        String finalUrl,
        Map<String, String> qualityUrls,
        Map<String, int> qualitySizes,
        Map<String, bool> qualityExactFlags,
        double? actualDurationSeconds,
      })?> _inspectMasterPlaylistAndSizes({
    required String playlistUrl,
    Map<String, String>? headers,
    required double fallbackDurationSeconds,
  }) async {
    try {
      final effectiveHeaders = ScraperApiService.inferVideoHeaders(
        playlistUrl,
        headers,
      );
      final lowerUrl = playlistUrl.toLowerCase();
      final isLikelyPlaylist =
          lowerUrl.contains('.m3u8') || lowerUrl.contains('/playlist/');
      final res = await _dio.get<List<int>>(
        playlistUrl,
        options: Options(
          responseType: ResponseType.bytes,
          headers: {
            ...?effectiveHeaders,
            if (!isLikelyPlaylist) 'Range': 'bytes=0-262143',
          },
          receiveTimeout: const Duration(seconds: 10),
          validateStatus: (status) => status != null && status >= 200 && status < 400,
        ),
      );

      final bytes = res.data;
      if (bytes == null || bytes.isEmpty) return null;
      final finalUrl = res.realUri.toString().isNotEmpty
          ? res.realUri.toString()
          : playlistUrl;

      final estimator = ExactStreamSizeEstimator(_dio);

      // Tier 1: Direct binary MP4/MKV instead of an M3U8 text playlist (100.00% exact)
      if (TsSegmentUtils.isFmp4Segment(bytes)) {
        int? totalLen;
        final contentRange = res.headers.value('content-range');
        if (contentRange != null && contentRange.contains('/')) {
          totalLen = int.tryParse(contentRange.split('/').last.trim());
        }
        totalLen ??= int.tryParse(res.headers.value('content-length') ?? '');
        totalLen ??= await estimator.probeExactResourceBytes(
          finalUrl,
          headers: effectiveHeaders,
        );
        final sizes = <String, int>{};
        final exactFlags = <String, bool>{};
        if (totalLen != null && totalLen > 1024 * 1024) {
          for (final label in const ['1080p', '720p', '480p', '360p']) {
            sizes[label] = totalLen;
            exactFlags[label] = true;
          }
        }
        return (
          finalUrl: finalUrl,
          qualityUrls: <String, String>{},
          qualitySizes: sizes,
          qualityExactFlags: exactFlags,
          actualDurationSeconds: null,
        );
      }

      final text = utf8.decode(bytes, allowMalformed: true);
      if (!text.contains('#EXTM3U')) return null;

      final qualityUrls = <String, String>{};
      final qualitySizes = <String, int>{};
      final qualityExactFlags = <String, bool>{};
      double durationSec = fallbackDurationSeconds;

      if (text.contains('#EXT-X-STREAM-INF')) {
        final master = _HlsMasterPlaylist.parse(text, finalUrl);
        final variantByLabel = <String, _HlsVariantInfo>{};
        final uniqueVideoVariants = <String, _HlsVariantInfo>{};
        final uniqueAudioUrls = <String>{};

        for (final label in const ['1080p', '720p', '480p', '360p']) {
          final variant = master.selectVariantForQuality(label);
          if (variant != null) {
            qualityUrls[label] = variant.url;
            variantByLabel[label] = variant;
            uniqueVideoVariants.putIfAbsent(variant.url, () => variant);
            final audio = master.selectAudioForVariant(variant);
            if (audio != null && audio.url.isNotEmpty) {
              uniqueAudioUrls.add(audio.url);
            }
          }
        }

        // Probe unique audio renditions ONCE and reuse across all variants sharing them
        final audioEstByUrl = <String, ExactSizeEstimate?>{};
        final videoEstByUrl = <String, ExactSizeEstimate?>{};

        try {
          await Future.wait([
            ...uniqueAudioUrls.map((audioUrl) async {
              final audioHdrs = ScraperApiService.inferVideoHeaders(
                audioUrl,
                effectiveHeaders,
              );
              audioEstByUrl[audioUrl] = await estimator.estimateMediaPlaylistBytes(
                playlistUrl: audioUrl,
                headers: audioHdrs,
                maxStratifiedSamples: 6,
                fullSweepThreshold: 32,
              );
            }),
            ...uniqueVideoVariants.entries.map((entry) async {
              final vUrl = entry.key;
              final variant = entry.value;
              final videoHdrs = ScraperApiService.inferVideoHeaders(
                vUrl,
                effectiveHeaders,
              );
              videoEstByUrl[vUrl] = await estimator.estimateMediaPlaylistBytes(
                playlistUrl: vUrl,
                headers: videoHdrs,
                maxStratifiedSamples: 24,
                fullSweepThreshold: 48,
                fallbackBandwidthBps: variant.bandwidth,
              );
            }),
          ]).timeout(const Duration(seconds: 7));
        } catch (_) {}

        for (final entry in variantByLabel.entries) {
          final label = entry.key;
          final variant = entry.value;
          final videoEst = videoEstByUrl[variant.url];
          final audio = master.selectAudioForVariant(variant);
          final audioEst = audio != null ? audioEstByUrl[audio.url] : null;

          if (videoEst != null && videoEst.bytes > 0) {
            final totalBytes = videoEst.bytes + (audioEst?.bytes ?? 0);
            qualitySizes[label] = totalBytes;
            qualityExactFlags[label] = videoEst.isExact;
            if (videoEst.durationSeconds != null &&
                videoEst.durationSeconds! > 60) {
              durationSec = videoEst.durationSeconds!;
            }
          } else if (variant.bandwidth != null && variant.bandwidth! > 0) {
            qualitySizes[label] =
                ((variant.bandwidth! / 8.0) * durationSec).round();
            qualityExactFlags[label] = false;
          }
        }
      } else if (text.contains('#EXTINF:')) {
        final singleEst = await estimator
            .estimateMediaPlaylistBytes(
              playlistUrl: finalUrl,
              preFetchedContent: text,
              headers: effectiveHeaders,
              maxStratifiedSamples: 24,
              fullSweepThreshold: 48,
            )
            .timeout(const Duration(seconds: 7), onTimeout: () => null);
        if (singleEst != null) {
          if (singleEst.durationSeconds != null &&
              singleEst.durationSeconds! > 60) {
            durationSec = singleEst.durationSeconds!;
          }
          if (singleEst.bytes > 0) {
            for (final label in const ['1080p', '720p', '480p', '360p']) {
              qualitySizes[label] = singleEst.bytes;
              qualityExactFlags[label] = singleEst.isExact;
            }
          }
        } else {
          double sumDur = 0;
          for (final line in text.split(RegExp(r'\r?\n'))) {
            final m = RegExp(r'^#EXTINF:([0-9.]+)').firstMatch(line.trim());
            if (m != null) {
              sumDur += double.tryParse(m.group(1)!) ?? 0;
            }
          }
          if (sumDur > 60) durationSec = sumDur;
        }
      }

      return (
        finalUrl: finalUrl,
        qualityUrls: qualityUrls,
        qualitySizes: qualitySizes,
        qualityExactFlags: qualityExactFlags,
        actualDurationSeconds: durationSec,
      );
    } catch (e) {
      debugPrint('[VideoDownloadService] _inspectMasterPlaylistAndSizes note: $e');
      return null;
    }
  }

  /// Downloads an HLS stream (video + audio with AES-128 decryption & disguised segment unwrapping)
  /// or direct MP4 URL.
  ///
  /// Runs inside a dedicated Background Isolate in production so that AES-128 decryption,
  /// MPEG-TS byte alignment, and disk I/O never block the Main UI thread.
  Future<void> downloadStream({
    required String streamUrl,
    String masterPlaylistUrl = '',
    Map<String, String>? headers,
    required String targetFilePath,
    required int estimatedSizeBytes,
    String? preferredQuality,
    int? tmdbId,
    String? imdbId,
    int? season,
    int? episode,
    CancelToken? cancelToken,
    void Function({
      required int downloadedBytes,
      required int totalBytes,
      required double progress,
      required String speed,
    })? onProgress,
    void Function(DownloadFailoverSourceInfo failoverInfo)?
        onFailoverSourceSelected,
  }) async {
    if (_useBackgroundIsolate) {
      await _downloadInBackgroundIsolate(
        streamUrl: streamUrl,
        masterPlaylistUrl: masterPlaylistUrl,
        headers: headers,
        targetFilePath: targetFilePath,
        estimatedSizeBytes: estimatedSizeBytes,
        preferredQuality: preferredQuality,
        tmdbId: tmdbId,
        imdbId: imdbId,
        season: season,
        episode: episode,
        cancelToken: cancelToken,
        onProgress: onProgress,
        onFailoverSourceSelected: onFailoverSourceSelected,
      );
      return;
    }

    await _downloadStreamInternal(
      streamUrl: streamUrl,
      masterPlaylistUrl: masterPlaylistUrl,
      headers: headers,
      targetFilePath: targetFilePath,
      estimatedSizeBytes: estimatedSizeBytes,
      preferredQuality: preferredQuality,
      tmdbId: tmdbId,
      imdbId: imdbId,
      season: season,
      episode: episode,
      cancelToken: cancelToken,
      onProgress: onProgress,
      onFailoverSourceSelected: onFailoverSourceSelected,
    );
  }

  Future<void> _downloadInBackgroundIsolate({
    required String streamUrl,
    required String masterPlaylistUrl,
    required Map<String, String>? headers,
    required String targetFilePath,
    required int estimatedSizeBytes,
    required String? preferredQuality,
    required int? tmdbId,
    required String? imdbId,
    required int? season,
    required int? episode,
    required CancelToken? cancelToken,
    required void Function({
      required int downloadedBytes,
      required int totalBytes,
      required double progress,
      required String speed,
    })? onProgress,
    void Function(DownloadFailoverSourceInfo failoverInfo)?
        onFailoverSourceSelected,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      throw DioException(
        requestOptions: RequestOptions(path: streamUrl),
        type: DioExceptionType.cancel,
      );
    }

    final receivePort = ReceivePort();
    final completer = Completer<void>();
    Isolate? isolate;
    SendPort? workerCommandPort;

    cancelToken?.whenCancel.then((_) {
      workerCommandPort?.send('cancel');
    });

    final sub = receivePort.listen((message) {
      if (message is SendPort) {
        workerCommandPort = message;
        if (cancelToken?.isCancelled ?? false) {
          workerCommandPort?.send('cancel');
        }
        return;
      }

      if (message is Map) {
        final type = message['type'];
        if (type == 'progress') {
          onProgress?.call(
            downloadedBytes: (message['downloadedBytes'] as num?)?.toInt() ?? 0,
            totalBytes: (message['totalBytes'] as num?)?.toInt() ?? 0,
            progress: (message['progress'] as num?)?.toDouble() ?? 0.0,
            speed: (message['speed'] as String?) ?? '0 KB/s',
          );
        } else if (type == 'failover_source') {
          final rawSubs = message['subtitles'] as List? ?? const [];
          final parsedSubs = <SubtitleInfo>[];
          for (final item in rawSubs) {
            if (item is Map) {
              final dlUrl = (item['downloadUrl'] as String?) ?? '';
              parsedSubs.add(
                SubtitleInfo(
                  id: (item['id'] as String?) ?? '',
                  language: (item['language'] as String?) ?? 'en',
                  languageName: (item['languageName'] as String?) ?? 'English',
                  fileName: (item['fileName'] as String?) ?? 'subtitle.vtt',
                  downloadCount: (item['downloadCount'] as num?)?.toInt() ?? 0,
                  downloadUrl: dlUrl.isNotEmpty ? dlUrl : null,
                ),
              );
            }
          }
          onFailoverSourceSelected?.call(
            DownloadFailoverSourceInfo(
              providerName: (message['providerName'] as String?) ?? 'Backup',
              masterPlaylistUrl: (message['masterPlaylistUrl'] as String?) ?? '',
              streamSubtitles: parsedSubs,
            ),
          );
        } else if (type == 'done') {
          if (!completer.isCompleted) {
            completer.complete();
          }
        } else if (type == 'error') {
          if (!completer.isCompleted) {
            final isCancelled = (message['cancelled'] == true) ||
                (cancelToken?.isCancelled ?? false);
            if (isCancelled) {
              completer.completeError(
                DioException(
                  requestOptions: RequestOptions(path: streamUrl),
                  type: DioExceptionType.cancel,
                ),
              );
            } else {
              completer.completeError(
                Exception((message['message'] as String?) ?? 'Gagal mengunduh stream.'),
              );
            }
          }
        }
        return;
      }

      if (message is List && message.length == 2 && !completer.isCompleted) {
        // Isolate uncaught error
        completer.completeError(Exception('Background isolate error: ${message.first}'));
      } else if (message == null && !completer.isCompleted) {
        // Isolate exited unexpectedly
        if (cancelToken?.isCancelled ?? false) {
          completer.completeError(
            DioException(
              requestOptions: RequestOptions(path: streamUrl),
              type: DioExceptionType.cancel,
            ),
          );
        } else {
          completer.completeError(
            Exception('Background download isolate berhenti secara tak terduga.'),
          );
        }
      }
    });

    try {
      isolate = await Isolate.spawn<_IsolateDownloadConfig>(
        _downloadIsolateEntryPoint,
        _IsolateDownloadConfig(
          mainSendPort: receivePort.sendPort,
          streamUrl: streamUrl,
          masterPlaylistUrl: masterPlaylistUrl,
          headers: headers,
          targetFilePath: targetFilePath,
          estimatedSizeBytes: estimatedSizeBytes,
          preferredQuality: preferredQuality,
          tmdbId: tmdbId,
          imdbId: imdbId,
          season: season,
          episode: episode,
        ),
        onError: receivePort.sendPort,
        onExit: receivePort.sendPort,
      );
      await completer.future;
    } finally {
      await sub.cancel();
      receivePort.close();
      isolate?.kill(priority: Isolate.immediate);
    }
  }

  Future<void> _downloadStreamInternal({
    required String streamUrl,
    String masterPlaylistUrl = '',
    Map<String, String>? headers,
    required String targetFilePath,
    required int estimatedSizeBytes,
    String? preferredQuality,
    int? tmdbId,
    String? imdbId,
    int? season,
    int? episode,
    CancelToken? cancelToken,
    void Function({
      required int downloadedBytes,
      required int totalBytes,
      required double progress,
      required String speed,
    })? onProgress,
    void Function(DownloadFailoverSourceInfo failoverInfo)?
        onFailoverSourceSelected,
  }) async {
    final triedProviderCodes = <String>{};
    final initialProbe = '$streamUrl $masterPlaylistUrl'.toLowerCase();
    if (initialProbe.contains('vixsrc') ||
        initialProbe.contains('vix-content') ||
        initialProbe.contains('vixcloud')) {
      triedProviderCodes.add(VideoProvider.directVixSrc.codeName);
    }

    try {
      await _downloadStreamFromSingleSource(
        streamUrl: streamUrl,
        masterPlaylistUrl: masterPlaylistUrl,
        headers: headers,
        targetFilePath: targetFilePath,
        estimatedSizeBytes: estimatedSizeBytes,
        preferredQuality: preferredQuality,
        tmdbId: tmdbId,
        imdbId: imdbId,
        season: season,
        episode: episode,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
      return;
    } catch (primaryError) {
      final isCancelled = (cancelToken?.isCancelled ?? false) ||
          (primaryError is DioException &&
              primaryError.type == DioExceptionType.cancel);
      if (isCancelled || tmdbId == null || tmdbId <= 0) {
        rethrow;
      }

      debugPrint(
        '[VideoDownloadService] Primary download source failed ($primaryError). '
        'Starting automatic healthy-provider failover for tmdbId=$tmdbId...',
      );

      Object lastError = primaryError;
      int backupAttempts = 0;
      const int maxBackupAttempts = 3;

      while (backupAttempts < maxBackupAttempts) {
        if (cancelToken?.isCancelled ?? false) {
          throw DioException(
            requestOptions: RequestOptions(path: streamUrl),
            type: DioExceptionType.cancel,
          );
        }

        onProgress?.call(
          downloadedBytes: 0,
          totalBytes: estimatedSizeBytes,
          progress: 0.0,
          speed: 'Beralih ke server cadangan...',
        );

        final backup = await _findNextHealthyBackupSource(
          tmdbId: tmdbId,
          season: season,
          episode: episode,
          preferredQuality: preferredQuality,
          triedProviderCodes: triedProviderCodes,
          cancelToken: cancelToken,
        );
        if (backup == null) break;

        backupAttempts++;
        debugPrint(
          '[VideoDownloadService] Failover attempt #$backupAttempts using '
          '${backup.providerName}: ${backup.streamUrl} '
          '(${backup.streamSubtitles.length} backup subtitles)',
        );
        // Notify DownloadNotifier immediately so subtitles re-sync to the
        // healthy backup server's timing in parallel with video download!
        onFailoverSourceSelected?.call(
          DownloadFailoverSourceInfo(
            providerName: backup.providerName,
            masterPlaylistUrl: backup.masterPlaylistUrl,
            streamSubtitles: backup.streamSubtitles,
          ),
        );
        try {
          await _downloadStreamFromSingleSource(
            streamUrl: backup.streamUrl,
            masterPlaylistUrl: backup.masterPlaylistUrl,
            headers: backup.headers,
            targetFilePath: targetFilePath,
            estimatedSizeBytes: estimatedSizeBytes,
            preferredQuality: preferredQuality,
            tmdbId: tmdbId,
            imdbId: imdbId,
            season: season,
            episode: episode,
            cancelToken: cancelToken,
            onProgress: onProgress,
          );
          return;
        } catch (backupError) {
          final backupCancelled = (cancelToken?.isCancelled ?? false) ||
              (backupError is DioException &&
                  backupError.type == DioExceptionType.cancel);
          if (backupCancelled) rethrow;
          debugPrint(
            '[VideoDownloadService] Backup provider ${backup.providerName} failed: $backupError',
          );
          lastError = backupError;
        }
      }

      throw lastError;
    }
  }

  /// Finds the next untried provider from [_providerLoader] whose stream passes
  /// a fast 2-segment media health check (rejecting HTTP 500 broken edge servers
  /// and fake-image placeholder streams before starting a full download).
  Future<({
    String providerName,
    String streamUrl,
    String masterPlaylistUrl,
    Map<String, String>? headers,
    List<SubtitleInfo> streamSubtitles,
  })?> _findNextHealthyBackupSource({
    required int tmdbId,
    int? season,
    int? episode,
    String? preferredQuality,
    required Set<String> triedProviderCodes,
    CancelToken? cancelToken,
  }) async {
    const animeOnlyIds = {'animekai', 'animepahe', 'anikoto', 'animeyy'};
    List<VideoProvider> providers;
    try {
      providers = await _providerLoader.getAvailableProviders();
    } catch (_) {
      providers = ProviderLoaderService.fallbackScraperProviders;
    }

    for (final provider in providers) {
      if (cancelToken?.isCancelled ?? false) return null;
      if (triedProviderCodes.contains(provider.codeName)) continue;
      if (provider.apiId == 'moviepire') continue;
      if (provider.apiId != null && animeOnlyIds.contains(provider.apiId)) {
        continue;
      }
      triedProviderCodes.add(provider.codeName);

      ProviderLoadResult result;
      try {
        result = await _providerLoader.loadFromProvider(
          provider: provider,
          tmdbId: tmdbId,
          season: season,
          episode: episode,
        );
      } catch (_) {
        continue;
      }

      if (!result.hasPlayableStreams) continue;
      final links = result.videoLinks!;
      final bestLink = _pickLinkForQuality(links, preferredQuality);
      final candidateUrl = bestLink.url ?? '';
      if (candidateUrl.isEmpty) continue;

      final candidateHeaders = ScraperApiService.inferVideoHeaders(
        candidateUrl,
        bestLink.headers,
      );

      final healthy = await _probeCandidateDownloadSource(
        url: candidateUrl,
        headers: candidateHeaders ?? const {},
        preferredQuality: preferredQuality,
        cancelToken: cancelToken,
      );
      if (!healthy) {
        debugPrint(
          '[VideoDownloadService] Skipping unhealthy backup provider ${provider.displayName}',
        );
        continue;
      }

      final backupSubs = <SubtitleInfo>[
        if (result.subtitleLinks != null)
          for (final sub in result.subtitleLinks!) sub.toSubtitleInfo(),
      ];

      return (
        providerName: provider.displayName,
        streamUrl: candidateUrl,
        masterPlaylistUrl: candidateUrl,
        headers: candidateHeaders,
        streamSubtitles: backupSubs,
      );
    }
    return null;
  }

  RegularVideoLinks _pickLinkForQuality(
    List<RegularVideoLinks> links,
    String? preferredQuality,
  ) {
    if (links.length == 1 || preferredQuality == null || preferredQuality.isEmpty) {
      return links.first;
    }
    final target = preferredQuality.toLowerCase();
    for (final link in links) {
      final q = (link.quality ?? '').toLowerCase();
      if (q.contains(target)) return link;
    }
    return links.first;
  }

  /// Fast 2-segment pre-flight check (first + middle segment) ensuring a backup
  /// stream actually returns HTTP 200 and genuine media data (not HTTP 500 or
  /// tiny 72-byte fake image placeholders).
  Future<bool> _probeCandidateDownloadSource({
    required String url,
    required Map<String, String> headers,
    String? preferredQuality,
    CancelToken? cancelToken,
  }) async {
    try {
      final cleanPath = Uri.tryParse(url)?.path.toLowerCase() ?? url.toLowerCase();
      if ((cleanPath.endsWith('.mp4') || cleanPath.endsWith('.mkv')) &&
          !cleanPath.endsWith('.m3u8')) {
        final res = await _dio.get<List<int>>(
          url,
          options: Options(
            responseType: ResponseType.bytes,
            headers: {...headers, 'Range': 'bytes=0-1023', 'Accept-Encoding': 'identity'},
            receiveTimeout: const Duration(seconds: 10),
          ),
          cancelToken: cancelToken,
        );
        final bytes = res.data ?? const <int>[];
        return bytes.length >= 16 && !TsSegmentUtils.looksLikeErrorDocument(bytes);
      }

      final fetched = await _fetchPlaylistOrDetectBinary(url, headers, cancelToken);
      if (fetched == null) return false;
      if (fetched.isDirectBinary) return true;

      final resolved = await _resolveVideoAndAudioPlaylists(
        initialText: fetched.text,
        initialFinalUrl: fetched.finalUrl,
        requestedStreamUrl: url,
        preferredQuality: preferredQuality,
        headers: headers,
        cancelToken: cancelToken,
      );
      final tasks = resolved.video.tasks;
      if (tasks.isEmpty) return false;

      final sampleIndices = <int>{0, tasks.length ~/ 2};
      for (final idx in sampleIndices) {
        final t = tasks[idx];
        final res = await _dio.get<List<int>>(
          t.url,
          options: Options(
            responseType: ResponseType.bytes,
            headers: {
              ...headers,
              'Accept-Encoding': 'identity',
              if (t.byteRangeHeader != null) 'Range': t.byteRangeHeader!,
            },
            receiveTimeout: const Duration(seconds: 12),
          ),
          cancelToken: cancelToken,
        );
        final data = res.data;
        if (data == null || data.length < 512) return false;
        if (TsSegmentUtils.looksLikeErrorDocument(data)) return false;
        // For unencrypted segments, validate genuine media immediately (rejects fake WebP/PNG placeholders)
        if (t.keyUrl == null || t.keyUrl!.isEmpty) {
          final cleaned = TsSegmentUtils.stripPaddingAndAlign(data, isEncrypted: false);
          if (!TsSegmentUtils.isValidMediaSegment(cleaned, allowRawAudio: false)) {
            return false;
          }
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _downloadStreamFromSingleSource({
    required String streamUrl,
    String masterPlaylistUrl = '',
    Map<String, String>? headers,
    required String targetFilePath,
    required int estimatedSizeBytes,
    String? preferredQuality,
    int? tmdbId,
    String? imdbId,
    int? season,
    int? episode,
    CancelToken? cancelToken,
    void Function({
      required int downloadedBytes,
      required int totalBytes,
      required double progress,
      required String speed,
    })? onProgress,
  }) async {
    final targetFile = File(targetFilePath);
    final targetDir = targetFile.parent;
    await targetDir.create(recursive: true);

    var currentStreamUrl = streamUrl;
    var currentMasterUrl = masterPlaylistUrl;
    var effectiveHeaders = <String, String>{
      ...?ScraperApiService.inferVideoHeaders(
        currentStreamUrl.isNotEmpty ? currentStreamUrl : currentMasterUrl,
        headers,
      ),
    };

    // Ensure .nomedia file in download folder so media is strictly private to Cineva
    try {
      final noMedia = File('${targetDir.path}/.nomedia');
      if (!await noMedia.exists()) {
        await noMedia.writeAsString('');
      }
    } catch (_) {}

    // Helper to dynamically refresh expired stream URLs using TMDB/IMDb metadata,
    // with automatic multi-provider failover if the primary provider returns 403/empty.
    Future<bool> refreshExpiredSource({bool skipPrimaryVixSrc = false}) async {
      if (tmdbId == null || tmdbId <= 0) return false;
      try {
        debugPrint(
          '[VideoDownloadService] Refreshing stream URL for tmdbId=$tmdbId ($preferredQuality, skipVix=$skipPrimaryVixSrc)...',
        );
        if (!skipPrimaryVixSrc) {
          final options = await resolveResolutionOptions(
            tmdbId: tmdbId,
            imdbId: imdbId,
            season: season,
            episode: episode,
          );
          if (options.isNotEmpty) {
            final matched = preferredQuality != null
                ? options.firstWhere(
                    (o) => o.label == preferredQuality,
                    orElse: () => options.first,
                  )
                : options.first;
            currentStreamUrl = matched.streamUrl;
            currentMasterUrl = matched.masterPlaylistUrl;
            effectiveHeaders = <String, String>{
              ...?ScraperApiService.inferVideoHeaders(
                currentStreamUrl,
                matched.headers,
              ),
            };
            if (currentStreamUrl.isNotEmpty) return true;
          }
        }

        // Fallback directly to multi-provider cluster (Cinejoy, Movy, etc.)
        final selection = await _providerLoader.loadFirstSuccessful(
          tmdbId: tmdbId,
          season: season,
          episode: episode,
        );
        if (selection != null && selection.result.hasPlayableStreams) {
          final links = selection.result.videoLinks!;
          final first = links.first;
          final fallbackUrl = first.url ?? '';
          if (fallbackUrl.isNotEmpty) {
            currentStreamUrl = fallbackUrl;
            currentMasterUrl = fallbackUrl;
            effectiveHeaders = <String, String>{
              ...?ScraperApiService.inferVideoHeaders(
                fallbackUrl,
                first.headers,
              ),
            };
            debugPrint(
              '[VideoDownloadService] Switched download to fallback provider: ${selection.provider.displayName}',
            );
            return true;
          }
        }
        return false;
      } catch (e) {
        debugPrint('[VideoDownloadService] refreshExpiredSource error: $e');
        return false;
      }
    }

    if (currentStreamUrl.isEmpty) {
      await refreshExpiredSource();
    }
    if (currentStreamUrl.isEmpty) {
      throw Exception('URL stream tidak tersedia untuk diunduh.');
    }

    // 1. Check if streamUrl is a direct MP4/MKV file (by URL or by probing initial response)
    final cleanPath = Uri.tryParse(currentStreamUrl)?.path.toLowerCase() ??
        currentStreamUrl.toLowerCase();
    final looksLikeDirectMp4Url =
        (cleanPath.endsWith('.mp4') || cleanPath.endsWith('.mkv')) &&
        !cleanPath.endsWith('.m3u8');

    if (looksLikeDirectMp4Url) {
      await _downloadDirectMp4File(
        url: currentStreamUrl,
        targetDir: targetDir,
        headers: effectiveHeaders,
        estimatedSizeBytes: estimatedSizeBytes,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
      return;
    }

    // 2. Fetch and inspect initial playlist (or detect binary direct MP4 without .mp4 extension)
    //    and 3. Resolve Video & Audio Media Playlists, with automatic refresh + provider fallback
    //    if an upstream token expired (403) or a rendition playlist is unreachable.
    ({
      _ParsedMediaPlaylist video,
      _ParsedMediaPlaylist? audio,
    })? resolvedPlaylists;
    Object? lastResolveError;

    for (int sourceAttempt = 0; sourceAttempt < 3; sourceAttempt++) {
      if (sourceAttempt == 1) {
        if (tmdbId == null || tmdbId <= 0) break;
        if (!await refreshExpiredSource(skipPrimaryVixSrc: false)) continue;
      } else if (sourceAttempt == 2) {
        if (tmdbId == null || tmdbId <= 0) break;
        if (!await refreshExpiredSource(skipPrimaryVixSrc: true)) break;
      }

      final masterUrlToInspect =
          currentMasterUrl.isNotEmpty ? currentMasterUrl : currentStreamUrl;
      final initialFetch = await _fetchPlaylistOrDetectBinary(
        masterUrlToInspect,
        effectiveHeaders,
        cancelToken,
      );
      if (initialFetch == null) {
        lastResolveError = Exception(
          'Gagal mengambil manifest stream untuk diunduh.',
        );
        continue;
      }

      if (initialFetch.isDirectBinary) {
        await _downloadDirectMp4File(
          url: currentStreamUrl,
          targetDir: targetDir,
          headers: effectiveHeaders,
          estimatedSizeBytes: estimatedSizeBytes,
          cancelToken: cancelToken,
          onProgress: onProgress,
        );
        return;
      }

      try {
        final candidate = await _resolveVideoAndAudioPlaylists(
          initialText: initialFetch.text,
          initialFinalUrl: initialFetch.finalUrl,
          requestedStreamUrl: currentStreamUrl,
          preferredQuality: preferredQuality,
          headers: effectiveHeaders,
          cancelToken: cancelToken,
        );
        if (candidate.video.tasks.isNotEmpty) {
          resolvedPlaylists = candidate;
          break;
        }
        lastResolveError = Exception(
          'Tidak ada segmen video yang ditemukan dalam stream.',
        );
      } catch (e) {
        if (cancelToken?.isCancelled ?? false) rethrow;
        debugPrint(
          '[VideoDownloadService] Playlist resolve attempt ${sourceAttempt + 1} failed: $e',
        );
        lastResolveError = e;
      }
    }

    if (resolvedPlaylists == null || resolvedPlaylists.video.tasks.isEmpty) {
      throw lastResolveError ??
          Exception('Gagal mengambil manifest stream untuk diunduh.');
    }

    final videoMedia = resolvedPlaylists.video;
    final audioMedia = resolvedPlaylists.audio;

    // Guard against stale/foreign files from an earlier (possibly broken) attempt:
    // re-using them used to make a "download" finish instantly with garbage and
    // produce an unplayable black-screen video.
    await prepareDownloadWorkspace(
      targetDir,
      signature: buildDownloadSignature(
        quality: preferredQuality,
        videoSegments: videoMedia.tasks.length,
        audioSegments: audioMedia?.tasks.length ?? 0,
        videoSeconds: videoMedia.totalDurationSeconds,
        hasInit: videoMedia.initMap != null,
      ),
    );

    // Update effectiveHeaders if redirected to a known CDN (e.g. secretanchor / boats / vixcloud)
    final redirectedHeaders = ScraperApiService.inferVideoHeaders(
      videoMedia.finalPlaylistUrl,
      effectiveHeaders,
    );
    if (redirectedHeaders != null) {
      effectiveHeaders = redirectedHeaders;
    }

    // 4. Cache for AES-128 keys (supports key rotation & separate video/audio keys)
    final keyCache = <String, enc.Encrypter>{};
    Future<enc.Encrypter> getEncrypterForKeyUrl(String keyUrl) async {
      final existing = keyCache[keyUrl];
      if (existing != null) return existing;
      final keyBytes = await _downloadKeyBytes(
        keyUrl,
        cancelToken,
        effectiveHeaders,
      );
      final encrypter = enc.Encrypter(
        enc.AES(enc.Key(keyBytes), mode: enc.AESMode.cbc, padding: null),
      );
      keyCache[keyUrl] = encrypter;
      return encrypter;
    }

    Uint8List parseIv(String? ivHex, int sequenceNumber) {
      if (ivHex != null && ivHex.isNotEmpty) {
        String cleanHex = ivHex.startsWith('0x') || ivHex.startsWith('0X')
            ? ivHex.substring(2)
            : ivHex;
        cleanHex = cleanHex.padLeft(32, '0');
        if (cleanHex.length > 32) {
          cleanHex = cleanHex.substring(cleanHex.length - 32);
        }
        final iv = Uint8List(16);
        for (int i = 0; i < 16; i++) {
          iv[i] = int.parse(cleanHex.substring(i * 2, i * 2 + 2), radix: 16);
        }
        return iv;
      }
      final iv = Uint8List(16);
      final byteData = ByteData.view(iv.buffer);
      byteData.setUint64(8, sequenceNumber, Endian.big);
      return iv;
    }

    List<int> decryptSegmentBytes(
      List<int> cipherBytes,
      enc.Encrypter encrypter,
      Uint8List ivBytes,
    ) {
      final alignedLength = (cipherBytes.length ~/ 16) * 16;
      if (alignedLength == 0) return cipherBytes;
      final alignedCipher = cipherBytes.length == alignedLength
          ? (cipherBytes is Uint8List
              ? cipherBytes
              : Uint8List.fromList(cipherBytes))
          : Uint8List.fromList(cipherBytes.sublist(0, alignedLength));

      final encrypted = enc.Encrypted(alignedCipher);
      final iv = enc.IV(ivBytes);
      try {
        final decrypted = encrypter.decryptBytes(encrypted, iv: iv);
        return TsSegmentUtils.stripPaddingAndAlign(
          decrypted,
          isEncrypted: true,
        );
      } catch (e) {
        throw Exception('Gagal mendekripsi segmen video: $e');
      }
    }

    // 5. Download fMP4 Initialization Segments (#EXT-X-MAP) if present
    int initBytesDownloaded = 0;
    for (final initInfo in [videoMedia.initMap, audioMedia?.initMap]) {
      if (initInfo == null) continue;
      final initFile = File('${targetDir.path}/${initInfo.fileName}');
      if (await initFile.exists() && await initFile.length() > 128) {
        initBytesDownloaded += await initFile.length();
        continue;
      }

      List<int> initBytes = const <int>[];
      Object? lastInitErr;
      for (int attempt = 0; attempt < 3; attempt++) {
        try {
          final res = await _dio.get<List<int>>(
            initInfo.url,
            options: Options(
              responseType: ResponseType.bytes,
              headers: {
                ...effectiveHeaders,
                'Accept-Encoding': 'identity',
                if (initInfo.byteRangeHeader != null)
                  'Range': initInfo.byteRangeHeader!,
              },
            ),
            cancelToken: cancelToken,
          );
          final data = res.data ?? const <int>[];
          if (data.isNotEmpty) {
            initBytes = data;
            break;
          }
          lastInitErr = Exception('Segmen inisialisasi fMP4 kosong.');
        } catch (e) {
          if (cancelToken?.isCancelled ?? false) rethrow;
          lastInitErr = e;
          if (attempt < 2) {
            await Future.delayed(Duration(milliseconds: 350 * (attempt + 1)));
          }
        }
      }
      if (initBytes.isEmpty) {
        throw lastInitErr ??
            Exception('Gagal mengunduh segmen inisialisasi fMP4.');
      }
      if (initInfo.keyUrl != null && initInfo.keyUrl!.isNotEmpty) {
        if (!TsSegmentUtils.isFmp4Segment(initBytes)) {
          final encrypter = await getEncrypterForKeyUrl(initInfo.keyUrl!);
          final iv = parseIv(initInfo.ivHex, 0);
          initBytes = decryptSegmentBytes(initBytes, encrypter, iv);
        }
      } else {
        initBytes = TsSegmentUtils.unwrapDisguisedSegment(initBytes);
      }
      if (!TsSegmentUtils.isFmp4Segment(initBytes)) {
        throw Exception('Segmen inisialisasi fMP4 tidak valid.');
      }
      await initFile.writeAsBytes(initBytes);
      initBytesDownloaded += initBytes.length;
    }

    // Pre-fetch primary encryption keys before spawning parallel workers
    final initialKeyUrls = <String>{
      for (final t in videoMedia.tasks)
        if (t.keyUrl != null && t.keyUrl!.isNotEmpty) t.keyUrl!,
      if (audioMedia != null)
        for (final t in audioMedia.tasks)
          if (t.keyUrl != null && t.keyUrl!.isNotEmpty) t.keyUrl!,
    };
    for (final kUrl in initialKeyUrls) {
      await getEncrypterForKeyUrl(kUrl);
    }

    final videoTasks = videoMedia.tasks;
    final audioTasks = audioMedia?.tasks ?? <_HlsSegmentTask>[];
    final hasAudioTrack = audioTasks.isNotEmpty;
    final allTasks = <_HlsSegmentTask>[...videoTasks, ...audioTasks];
    final totalSegments = allTasks.length;

    // Real network throughput (sliding window over bytes as they arrive on the wire).
    final speedMeter = DownloadSpeedMeter();
    int downloadedBytes = initBytesDownloaded; // bytes stored on disk (used for size/progress display)
    int downloadedVideoBytes = 0;
    double downloadedVideoDurationSec = 0.0;
    int downloadedAudioBytes = 0;
    double downloadedAudioDurationSec = 0.0;
    final totalVideoDurationSec = videoMedia.totalDurationSeconds;
    final totalAudioDurationSec = audioMedia?.totalDurationSeconds ?? 0.0;
    int lastEmitMs = 0;
    String currentSpeed = '0 KB/s (0.0 Mbps)';

    // Adaptive concurrency: large fMP4 segments (2–8 MB each from Cinejoy/Movy)
    // run cleanly at 6 parallel workers without triggering 429/timeout starvation;
    // MPEG-TS segments run at 8 parallel workers for fast, Cloudflare-friendly throughput.
    final int concurrency = videoMedia.initMap != null ? 6 : 8;
    int nextClaimIndex = 0;
    int completedSegments = 0;
    bool hasError = false;
    Object? errorObj;
    Completer<bool>? refreshCompleter;
    int refreshAttempts = 0;
    DateTime? lastRefreshAt;

    final isSingleTrackFmp4 = videoMedia.initMap != null && !hasAudioTrack;
    final videoAssembler = _ProgressiveTrackAssembler(
      targetDir: targetDir,
      initFile: videoMedia.initMap != null
          ? File('${targetDir.path}/${videoMedia.initMap!.fileName}')
          : null,
      tasks: videoTasks,
      finalOutputFile: File(
        '${targetDir.path}/${isSingleTrackFmp4 ? OfflineMp4Builder.mp4Name : OfflineMp4Builder.videoTsName}',
      ),
      shouldStop: () => hasError || (cancelToken?.isCancelled ?? false),
    );
    final audioAssembler = hasAudioTrack
        ? _ProgressiveTrackAssembler(
            targetDir: targetDir,
            initFile: audioMedia?.initMap != null
                ? File('${targetDir.path}/${audioMedia!.initMap!.fileName}')
                : null,
            tasks: audioTasks,
            finalOutputFile: File('${targetDir.path}/${OfflineMp4Builder.audioTsName}'),
            shouldStop: () => hasError || (cancelToken?.isCancelled ?? false),
          )
        : null;

    void notifySegmentReady(_HlsSegmentTask task, {List<int>? bytes}) {
      if (task.isAudio) {
        audioAssembler?.markSegmentReady(task.index, bytes: bytes);
      } else {
        videoAssembler.markSegmentReady(task.index, bytes: bytes);
      }
    }

    // Synchronized mid-download URL refresh if signed segment URLs expire (401/403/410)
    Future<bool> triggerMidDownloadUrlRefresh() async {
      if (refreshCompleter != null) {
        return refreshCompleter!.future;
      }
      if (refreshAttempts >= 2 || tmdbId == null || tmdbId <= 0) {
        return false;
      }
      if (lastRefreshAt != null &&
          DateTime.now().difference(lastRefreshAt!) < const Duration(seconds: 25)) {
        return false;
      }
      refreshAttempts++;
      lastRefreshAt = DateTime.now();
      final currentCompleter = Completer<bool>();
      refreshCompleter = currentCompleter;
      try {
        final ok = await refreshExpiredSource();
        if (!ok) {
          currentCompleter.complete(false);
          return false;
        }
        final refreshedUrl =
            currentMasterUrl.isNotEmpty ? currentMasterUrl : currentStreamUrl;
        final fetched = await _fetchPlaylistOrDetectBinary(
          refreshedUrl,
          effectiveHeaders,
          cancelToken,
        );
        if (fetched == null || fetched.isDirectBinary) {
          currentCompleter.complete(false);
          return false;
        }
        final refreshedPlaylists = await _resolveVideoAndAudioPlaylists(
          initialText: fetched.text,
          initialFinalUrl: fetched.finalUrl,
          requestedStreamUrl: currentStreamUrl,
          preferredQuality: preferredQuality,
          headers: effectiveHeaders,
          cancelToken: cancelToken,
        );
        keyCache.clear();
        if (refreshedPlaylists.video.tasks.length == videoTasks.length) {
          for (int i = 0; i < videoTasks.length; i++) {
            videoTasks[i].url = refreshedPlaylists.video.tasks[i].url;
            videoTasks[i].keyUrl = refreshedPlaylists.video.tasks[i].keyUrl;
            videoTasks[i].ivHex = refreshedPlaylists.video.tasks[i].ivHex;
          }
        }
        if (refreshedPlaylists.audio != null &&
            refreshedPlaylists.audio!.tasks.length == audioTasks.length) {
          for (int i = 0; i < audioTasks.length; i++) {
            audioTasks[i].url = refreshedPlaylists.audio!.tasks[i].url;
            audioTasks[i].keyUrl = refreshedPlaylists.audio!.tasks[i].keyUrl;
            audioTasks[i].ivHex = refreshedPlaylists.audio!.tasks[i].ivHex;
          }
        }
        currentCompleter.complete(true);
        return true;
      } catch (_) {
        currentCompleter.complete(false);
        return false;
      } finally {
        if (identical(refreshCompleter, currentCompleter)) {
          refreshCompleter = null;
        }
      }
    }

    // Throttled progress emitter (max 2 updates/sec over isolate SendPort).
    void emitProgress({bool force = false}) {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (!force && now - lastEmitMs < 500) return;
      lastEmitMs = now;
      currentSpeed = speedMeter.formatted;
      final liveTotalBytes = ExactStreamSizeEstimator.computeLiveExactTotalBytes(
        downloadedVideoBytes: downloadedVideoBytes,
        downloadedVideoDurationSec: downloadedVideoDurationSec,
        totalVideoDurationSec: totalVideoDurationSec,
        downloadedAudioBytes: downloadedAudioBytes,
        downloadedAudioDurationSec: downloadedAudioDurationSec,
        totalAudioDurationSec: totalAudioDurationSec,
        initBytes: initBytesDownloaded,
        initialEstimateBytes: estimatedSizeBytes > 0
            ? estimatedSizeBytes
            : totalSegments * 524288,
        completedSegments: completedSegments,
        totalSegments: totalSegments,
      );
      onProgress?.call(
        downloadedBytes: downloadedBytes,
        totalBytes: liveTotalBytes,
        progress: (completedSegments / totalSegments).clamp(0.0, 1.0),
        speed: currentSpeed,
      );
    }

    // Turns a raw HTTP body into clean, verified media bytes (MPEG-TS / fMP4 / raw audio).
    // Throws if the result is not genuine media so the segment is retried and the download
    // can never "succeed" with garbage (which previously played as black screen, 00:00).
    Future<List<int>> processSegmentBytes(
      _HlsSegmentTask task,
      List<int> data,
    ) async {
      final allowRaw = task.isAudio;

      // Some CDNs advertise AES-128 but serve plain media: keep it as-is.
      if (TsSegmentUtils.isValidMediaSegment(data, allowRawAudio: allowRaw)) {
        if (!TsSegmentUtils.isFmp4Segment(data) &&
            !TsSegmentUtils.isTsSyncRun(data, 0)) {
          return data; // raw AAC/MP3 audio
        }
        return TsSegmentUtils.stripPaddingAndAlign(data, isEncrypted: false);
      }

      final keyUrl = task.keyUrl;
      if (keyUrl != null && keyUrl.isNotEmpty) {
        final encrypter = await getEncrypterForKeyUrl(keyUrl);
        final candidates = <Uint8List>[
          parseIv(task.ivHex, task.sequenceNumber),
          if (task.ivHex != null && task.ivHex!.isNotEmpty)
            parseIv(null, task.sequenceNumber),
          parseIv(null, task.index),
          Uint8List(16),
        ];
        final tried = <String>{};
        for (final iv in candidates) {
          if (!tried.add(iv.join(','))) continue;
          List<int> out;
          try {
            out = decryptSegmentBytes(data, encrypter, iv);
          } catch (_) {
            continue;
          }
          if (TsSegmentUtils.isValidMediaSegment(out, allowRawAudio: allowRaw)) {
            return out;
          }
        }
        throw Exception(
          'Segmen ${task.fileName} tidak valid setelah dekripsi (kunci/IV tidak cocok).',
        );
      }

      final out = TsSegmentUtils.stripPaddingAndAlign(data, isEncrypted: false);
      if (!TsSegmentUtils.isValidMediaSegment(out, allowRawAudio: allowRaw)) {
        throw Exception(
          'Segmen ${task.fileName} bukan data video yang valid (${data.length} byte).',
        );
      }
      return out;
    }

    Future<void> runWorker() async {
      while (true) {
        if (cancelToken?.isCancelled ?? false) {
          hasError = true;
          errorObj = DioException(
            requestOptions: RequestOptions(path: currentStreamUrl),
            type: DioExceptionType.cancel,
          );
          break;
        }
        if (hasError) break;

        if (nextClaimIndex >= totalSegments) break;
        final myIndex = nextClaimIndex++;
        final task = allTasks[myIndex];
        final chunkFile = File('${targetDir.path}/${task.fileName}');

        // Resume support: re-use segments already on disk ONLY if they are genuine media
        // (valid TS/fMP4 header). Leftovers are NOT counted into the speed meter.
        if (await chunkFile.exists()) {
          if (await isStoredSegmentUsable(
            chunkFile,
            allowRawAudio: task.isAudio,
          )) {
            final existingLen = await chunkFile.length();
            downloadedBytes += existingLen;
            if (task.isAudio) {
              downloadedAudioBytes += existingLen;
              downloadedAudioDurationSec += task.duration;
            } else {
              downloadedVideoBytes += existingLen;
              downloadedVideoDurationSec += task.duration;
            }
            completedSegments++;
            notifySegmentReady(task);
            emitProgress();
            continue;
          }
          try {
            await chunkFile.delete();
          } catch (_) {}
        }

        List<int>? outputBytes;
        int retries = 0;

        while (retries < 6 && outputBytes == null) {
          if (cancelToken?.isCancelled ?? false) break;
          try {
            final segHeaders = <String, String>{
              ...effectiveHeaders,
              // Binary payload: never let a CDN compress it (dart:io can't inflate brotli).
              'Accept-Encoding': 'identity',
              if (task.byteRangeHeader != null) 'Range': task.byteRangeHeader!,
            };
            int received = 0;
            final response = await _dio.get<List<int>>(
              task.url,
              options: Options(
                responseType: ResponseType.bytes,
                headers: segHeaders,
              ),
              cancelToken: cancelToken,
              onReceiveProgress: (rec, total) {
                final delta = rec - received;
                if (delta > 0) {
                  received = rec;
                  speedMeter.add(delta);
                  emitProgress();
                }
              },
            );
            final data = response.data;
            if (data == null || data.isEmpty) {
              throw Exception('Segmen kosong (${task.fileName})');
            }
            if (TsSegmentUtils.looksLikeErrorDocument(data)) {
              throw Exception(
                'Server mengembalikan halaman error pada segmen ${task.fileName}',
              );
            }

            outputBytes = await processSegmentBytes(task, data);
          } catch (e) {
            int? status;
            if (e is DioException) {
              status = e.response?.statusCode;
              if (status == 401 || status == 403 || status == 410) {
                await triggerMidDownloadUrlRefresh();
              }
            }
            retries++;
            if (retries >= 6) {
              if (!hasError) {
                hasError = true;
                errorObj = e;
              }
              return;
            }
            final baseDelayMs =
                (status == 429 || status == 503) ? 600 : 250;
            final delayMs = (baseDelayMs * (1 << (retries - 1))).clamp(250, 5000);
            await Future.delayed(Duration(milliseconds: delayMs));
          }
        }

        if (outputBytes != null && outputBytes.isNotEmpty) {
          // Write checkpoint segment file atomically FIRST so that if the
          // progressive assembler falls back to reading from disk outside its
          // 32-segment in-memory window, the file is guaranteed to exist.
          final tmp = File('${chunkFile.path}.part');
          await tmp.writeAsBytes(outputBytes);
          await tmp.rename(chunkFile.path);

          downloadedBytes += outputBytes.length;
          if (task.isAudio) {
            downloadedAudioBytes += outputBytes.length;
            downloadedAudioDurationSec += task.duration;
          } else {
            downloadedVideoBytes += outputBytes.length;
            downloadedVideoDurationSec += task.duration;
          }
          completedSegments++;
          notifySegmentReady(task, bytes: outputBytes);
        }

        emitProgress();
      }
    }

    try {
      final workers = <Future>[];
      final effectiveConcurrency =
          totalSegments < concurrency ? totalSegments : concurrency;
      for (int w = 0; w < effectiveConcurrency; w++) {
        workers.add(runWorker());
      }
      await Future.wait(workers);

      if (hasError && errorObj != null) {
        await videoAssembler.finalizeOrCleanup(success: false);
        await audioAssembler?.finalizeOrCleanup(success: false);
        throw errorObj!;
      }
      if (completedSegments < totalSegments) {
        await videoAssembler.finalizeOrCleanup(success: false);
        await audioAssembler?.finalizeOrCleanup(success: false);
        throw Exception(
          'Unduhan tidak lengkap ($completedSegments/$totalSegments segmen).',
        );
      }

      // Finish flushing the progressive assemblers (typically < 10ms since 99%+ was
      // already appended while network workers were downloading).
      await Future.wait([
        videoAssembler.finalizeOrCleanup(success: true),
        if (audioAssembler != null) audioAssembler.finalizeOrCleanup(success: true),
      ]);

      onProgress?.call(
        downloadedBytes: downloadedBytes,
        totalBytes: downloadedBytes > 0 ? downloadedBytes : estimatedSizeBytes,
        progress: 1.0,
        speed: 'Menyelesaikan unduhan...',
      );

      int targetDurationOf(List<_HlsSegmentTask> tasks) {
        double maxDur = 0;
        for (final t in tasks) {
          if (t.duration > maxDur) maxDur = t.duration;
        }
        return maxDur.ceil().clamp(1, 3600);
      }

      // 1. Write video.m3u8 (and video.cineva alias):
      //    When progressive assembly produced unified `video.ts` with exact per-segment
      //    byte offsets, write an RFC 8216 `#EXT-X-BYTERANGE` VOD playlist preserving
      //    every `#EXT-X-DISCONTINUITY` so libmpv gets instant O(1) seeking & zero PTS resets!
      final bool useVideoByteRange =
          !isSingleTrackFmp4 && videoAssembler.isComplete;
      final String videoContent;
      if (useVideoByteRange) {
        videoContent = OfflineMp4Builder.buildByteRangeMediaPlaylist(
          mediaFileName: OfflineMp4Builder.videoTsName,
          segments: videoAssembler.assembledRanges,
          initMapByteLength:
              videoMedia.initMap != null ? videoAssembler.initByteLength : 0,
        );
      } else {
        final videoM3u8 = StringBuffer()
          ..writeln('#EXTM3U')
          ..writeln('#EXT-X-VERSION:${videoMedia.initMap != null ? 6 : 3}')
          ..writeln('#EXT-X-TARGETDURATION:${targetDurationOf(videoTasks)}')
          ..writeln('#EXT-X-MEDIA-SEQUENCE:0')
          ..writeln('#EXT-X-PLAYLIST-TYPE:VOD');
        if (videoMedia.initMap != null) {
          videoM3u8.writeln('#EXT-X-MAP:URI="${videoMedia.initMap!.fileName}"');
        }
        for (final t in videoTasks) {
          if (t.hasDiscontinuity) {
            videoM3u8.writeln('#EXT-X-DISCONTINUITY');
          }
          videoM3u8.writeln('#EXTINF:${t.duration.toStringAsFixed(3)},');
          videoM3u8.writeln(t.fileName);
        }
        videoM3u8.writeln('#EXT-X-ENDLIST');
        videoContent = videoM3u8.toString();
      }
      await File('${targetDir.path}/video.m3u8').writeAsString(videoContent);
      await File('${targetDir.path}/video.cineva').writeAsString(videoContent);

      // 2. Write audio.m3u8 (and audio.cineva alias) if separate audio stream exists
      if (hasAudioTrack) {
        final bool useAudioByteRange =
            audioAssembler != null && audioAssembler.isComplete;
        final String audioContent;
        if (useAudioByteRange) {
          audioContent = OfflineMp4Builder.buildByteRangeMediaPlaylist(
            mediaFileName: OfflineMp4Builder.audioTsName,
            segments: audioAssembler.assembledRanges,
            initMapByteLength:
                audioMedia?.initMap != null ? audioAssembler.initByteLength : 0,
          );
        } else {
          final audioM3u8 = StringBuffer()
            ..writeln('#EXTM3U')
            ..writeln('#EXT-X-VERSION:${audioMedia?.initMap != null ? 6 : 3}')
            ..writeln('#EXT-X-TARGETDURATION:${targetDurationOf(audioTasks)}')
            ..writeln('#EXT-X-MEDIA-SEQUENCE:0')
            ..writeln('#EXT-X-PLAYLIST-TYPE:VOD');
          if (audioMedia?.initMap != null) {
            audioM3u8.writeln('#EXT-X-MAP:URI="${audioMedia!.initMap!.fileName}"');
          }
          for (final t in audioTasks) {
            if (t.hasDiscontinuity) {
              audioM3u8.writeln('#EXT-X-DISCONTINUITY');
            }
            audioM3u8.writeln('#EXTINF:${t.duration.toStringAsFixed(3)},');
            audioM3u8.writeln(t.fileName);
          }
          audioM3u8.writeln('#EXT-X-ENDLIST');
          audioContent = audioM3u8.toString();
        }
        await File('${targetDir.path}/audio.m3u8').writeAsString(audioContent);
        await File('${targetDir.path}/audio.cineva').writeAsString(audioContent);
      }

      // 3. Write master.m3u8 (standard offline HLS playlist)
      await OfflineMp4Builder.writeByteRangeMasterManifest(
        dir: targetDir,
        hasAudio: hasAudioTrack,
      );

      // 4. Write proprietary Cineva package metadata
      try {
        final metaFile = File('${targetDir.path}/cineva_package.json');
        await metaFile.writeAsString(
          '{"version":2,"package":"cineva_offline_bundle","createdAt":"${DateTime.now().toIso8601String()}"}',
        );
      } catch (_) {}

      debugPrint(
        '[VideoDownloadService] Offline Cineva media package successfully prepared in: ${targetDir.path}',
      );
    } catch (_) {
      rethrow;
    }
  }

  /// Downloads a direct binary MP4/MKV file to `video.mp4` inside [targetDir],
  /// never overwriting `master.m3u8` with binary bytes.
  Future<void> _downloadDirectMp4File({
    required String url,
    required Directory targetDir,
    required Map<String, String> headers,
    required int estimatedSizeBytes,
    CancelToken? cancelToken,
    void Function({
      required int downloadedBytes,
      required int totalBytes,
      required double progress,
      required String speed,
    })? onProgress,
  }) async {
    final mp4File = File('${targetDir.path}/${OfflineMp4Builder.mp4Name}');
    final speedMeter = DownloadSpeedMeter();
    int lastReceived = 0;
    int lastEmitMs = 0;

    await _dio.download(
      url,
      mp4File.path,
      options: Options(
        headers: {
          ...headers,
          'Accept-Encoding': 'identity',
        },
      ),
      cancelToken: cancelToken,
      onReceiveProgress: (received, total) {
        final delta = received - lastReceived;
        if (delta > 0) {
          speedMeter.add(delta);
          lastReceived = received;
        }

        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - lastEmitMs < 400 && received != total) return;
        lastEmitMs = now;

        final effectiveTotal = total > 0 ? total : estimatedSizeBytes;
        final prog = effectiveTotal > 0
            ? (received / effectiveTotal).clamp(0.0, 1.0)
            : 0.0;

        onProgress?.call(
          downloadedBytes: received,
          totalBytes: effectiveTotal,
          progress: prog,
          speed: speedMeter.formatted,
        );
      },
    );

    // The payload must really be an MP4 container, not an HTML/JSON error page.
    RandomAccessFile? raf;
    try {
      raf = await mp4File.open();
      final head = await raf.read(64);
      final isMkv = head.length > 4 &&
          head[0] == 0x1A &&
          head[1] == 0x45 &&
          head[2] == 0xDF &&
          head[3] == 0xA3;
      if (!TsSegmentUtils.isFmp4Segment(head) && !isMkv) {
        try {
          await raf.close();
          raf = null;
          await mp4File.delete();
        } catch (_) {}
        throw Exception('File unduhan bukan video yang valid.');
      }
    } finally {
      try {
        await raf?.close();
      } catch (_) {}
    }
  }

  /// Fetches a playlist URL and detects whether it is an `#EXTM3U` text manifest
  /// or a direct binary media stream (MP4/fMP4).
  Future<({String text, String finalUrl, bool isDirectBinary})?>
      _fetchPlaylistOrDetectBinary(
    String url,
    Map<String, String> headers,
    CancelToken? cancelToken,
  ) async {
    try {
      final res = await _dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          headers: headers.isNotEmpty ? headers : null,
        ),
        cancelToken: cancelToken,
      );
      final bytes = res.data;
      if (bytes == null || bytes.isEmpty) return null;

      final finalUrl =
          res.realUri.toString().isNotEmpty ? res.realUri.toString() : url;
      final ct = (res.headers.value('content-type') ?? '').toLowerCase();

      if (TsSegmentUtils.isFmp4Segment(bytes) ||
          ct.contains('video/mp4') ||
          ct.contains('video/x-matroska')) {
        return (text: '', finalUrl: finalUrl, isDirectBinary: true);
      }

      final text = utf8.decode(bytes, allowMalformed: true);
      if (!text.contains('#EXTM3U')) {
        return null;
      }
      return (text: text, finalUrl: finalUrl, isDirectBinary: false);
    } catch (e) {
      debugPrint('[VideoDownloadService] _fetchPlaylistOrDetectBinary error: $e');
      return null;
    }
  }

  /// Resolves both video and audio media playlists starting from either a Master
  /// Playlist or a Media Playlist, selecting the variant matching [preferredQuality].
  Future<({
    _ParsedMediaPlaylist video,
    _ParsedMediaPlaylist? audio,
  })> _resolveVideoAndAudioPlaylists({
    required String initialText,
    required String initialFinalUrl,
    required String requestedStreamUrl,
    required String? preferredQuality,
    required Map<String, String> headers,
    CancelToken? cancelToken,
  }) async {
    String targetVideoUrl = requestedStreamUrl.isNotEmpty
        ? requestedStreamUrl
        : initialFinalUrl;
    String? targetAudioUrl;
    String? preFetchedVideoText;
    String? preFetchedVideoFinalUrl;

    if (initialText.contains('#EXT-X-STREAM-INF')) {
      final master = _HlsMasterPlaylist.parse(initialText, initialFinalUrl);
      final selectedVariant = master.selectVariantForQuality(preferredQuality);
      final selectedAudio = master.selectAudioForVariant(selectedVariant);

      if (selectedAudio != null && selectedAudio.url.isNotEmpty) {
        targetAudioUrl = selectedAudio.url;
      }

      if (selectedVariant != null && selectedVariant.url.isNotEmpty) {
        targetVideoUrl = selectedVariant.url;
      }
    } else if (initialText.contains('#EXTINF:')) {
      preFetchedVideoText = initialText;
      preFetchedVideoFinalUrl = initialFinalUrl;
    }

    final videoPlaylist = await _fetchAndParseMediaPlaylist(
      playlistUrl: targetVideoUrl,
      masterBaseUrl: initialFinalUrl,
      isAudio: false,
      preferredQuality: preferredQuality,
      headers: headers,
      cancelToken: cancelToken,
      preFetchedText: preFetchedVideoText,
      preFetchedFinalUrl: preFetchedVideoFinalUrl,
    );

    _ParsedMediaPlaylist? audioPlaylist;
    if (targetAudioUrl != null && targetAudioUrl.isNotEmpty) {
      try {
        audioPlaylist = await _fetchAndParseMediaPlaylist(
          playlistUrl: targetAudioUrl,
          masterBaseUrl: initialFinalUrl,
          isAudio: true,
          preferredQuality: preferredQuality,
          headers: headers,
          cancelToken: cancelToken,
        );
      } catch (e) {
        debugPrint('[VideoDownloadService] Audio playlist parse note: $e');
      }
    }

    return (video: videoPlaylist, audio: audioPlaylist);
  }

  /// Fetches a media playlist (following up to 3 nested playlist hops if needed)
  /// and parses all `#EXTINF` segments, `#EXT-X-MEDIA-SEQUENCE`, `#EXT-X-KEY`
  /// rotations, `#EXT-X-MAP` fMP4 init segments, and `#EXT-X-BYTERANGE`.
  Future<_ParsedMediaPlaylist> _fetchAndParseMediaPlaylist({
    required String playlistUrl,
    required String masterBaseUrl,
    required bool isAudio,
    required String? preferredQuality,
    required Map<String, String> headers,
    CancelToken? cancelToken,
    String? preFetchedText,
    String? preFetchedFinalUrl,
  }) async {
    String currentUrl = preFetchedFinalUrl ?? playlistUrl;
    String content = preFetchedText ?? '';

    for (int hop = 0; hop < 3; hop++) {
      if (content.isEmpty) {
        final effectiveHeaders =
            ScraperApiService.inferVideoHeaders(currentUrl, headers) ?? headers;
        final res = await _dio.get<String>(
          currentUrl,
          options: Options(
            responseType: ResponseType.plain,
            headers: effectiveHeaders.isNotEmpty ? effectiveHeaders : null,
          ),
          cancelToken: cancelToken,
        );
        content = res.data ?? '';
        if (res.realUri.toString().isNotEmpty) {
          currentUrl = res.realUri.toString();
        }
      }

      if (content.contains('#EXT-X-STREAM-INF')) {
        final nestedMaster = _HlsMasterPlaylist.parse(content, currentUrl);
        final variant = nestedMaster.selectVariantForQuality(preferredQuality);
        if (variant != null && variant.url.isNotEmpty) {
          currentUrl = variant.url;
          content = '';
          continue;
        }
      }

      if (content.contains('#EXTINF:')) {
        break;
      }

      // Check if it's a single-URI wrapper playlist without #EXTINF
      final lines = content.split(RegExp(r'\r?\n'));
      final childUri = lines
          .map((l) => l.trim())
          .firstWhere(
            (l) => l.isNotEmpty && !l.startsWith('#'),
            orElse: () => '',
          );
      if (childUri.isNotEmpty) {
        currentUrl = HlsUrlResolver.resolve(childUri, currentUrl);
        content = '';
        continue;
      }
      break;
    }

    final lines = content.split(RegExp(r'\r?\n'));
    int mediaSequence = 0;
    String? activeKeyUrl;
    String? activeIvHex;
    String? pendingByteRange;
    bool pendingDiscontinuity = false;
    int byteRangeAutoOffset = 0;
    _HlsInitMapInfo? initMap;
    final tasks = <_HlsSegmentTask>[];
    double totalDuration = 0;

    final prefix = isAudio ? 'a_' : 'v_';

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;

      if (line == '#EXT-X-DISCONTINUITY') {
        pendingDiscontinuity = true;
      } else if (line.startsWith('#EXT-X-MEDIA-SEQUENCE:')) {
        final seqStr = line.substring('#EXT-X-MEDIA-SEQUENCE:'.length).trim();
        mediaSequence = int.tryParse(seqStr) ?? 0;
      } else if (line.startsWith('#EXT-X-KEY:')) {
        if (line.contains('METHOD=NONE')) {
          activeKeyUrl = null;
          activeIvHex = null;
        } else if (line.contains('AES-128')) {
          final uriMatch = RegExp(r'URI="([^"]+)"').firstMatch(line);
          final ivMatch = RegExp(r'IV=0x([0-9a-fA-F]+)').firstMatch(line);
          if (uriMatch != null) {
            activeKeyUrl = _resolveKeyUrl(
              uriMatch.group(1)!,
              currentUrl,
              masterBaseUrl,
            );
          }
          activeIvHex = ivMatch?.group(1);
        }
      } else if (line.startsWith('#EXT-X-MAP:')) {
        final uriMatch = RegExp(r'URI="([^"]+)"').firstMatch(line);
        if (uriMatch != null) {
          final mapUrl = HlsUrlResolver.resolve(uriMatch.group(1)!, currentUrl);
          String? mapRangeHeader;
          final brMatch = RegExp(r'BYTERANGE="(\d+)(?:@(\d+))?"').firstMatch(line);
          if (brMatch != null) {
            final len = int.parse(brMatch.group(1)!);
            final start = int.tryParse(brMatch.group(2) ?? '0') ?? 0;
            mapRangeHeader = 'bytes=$start-${start + len - 1}';
          }
          initMap = _HlsInitMapInfo(
            url: mapUrl,
            fileName: isAudio ? 'init_a.mp4' : 'init_v.mp4',
            keyUrl: activeKeyUrl,
            ivHex: activeIvHex,
            byteRangeHeader: mapRangeHeader,
          );
        }
      } else if (line.startsWith('#EXT-X-BYTERANGE:')) {
        final brSpec = line.substring('#EXT-X-BYTERANGE:'.length).trim();
        final parts = brSpec.split('@');
        final len = int.tryParse(parts[0]) ?? 0;
        if (len > 0) {
          final start = parts.length > 1
              ? (int.tryParse(parts[1]) ?? byteRangeAutoOffset)
              : byteRangeAutoOffset;
          final end = start + len - 1;
          pendingByteRange = 'bytes=$start-$end';
          byteRangeAutoOffset = end + 1;
        }
      } else if (line.startsWith('#EXTINF:')) {
        final durMatch = RegExp(r'#EXTINF:([0-9.]+)').firstMatch(line);
        final dur = durMatch != null
            ? (double.tryParse(durMatch.group(1)!) ?? 4.0)
            : 4.0;

        // Find the next non-empty, non-comment URI line (allowing intermediate tags like #EXT-X-BYTERANGE)
        String? segUri;
        for (int j = i + 1; j < lines.length; j++) {
          final nextLine = lines[j].trim();
          if (nextLine.isEmpty) continue;
          if (nextLine.startsWith('#EXT-X-BYTERANGE:')) {
            final brSpec = nextLine.substring('#EXT-X-BYTERANGE:'.length).trim();
            final parts = brSpec.split('@');
            final len = int.tryParse(parts[0]) ?? 0;
            if (len > 0) {
              final start = parts.length > 1
                  ? (int.tryParse(parts[1]) ?? byteRangeAutoOffset)
                  : byteRangeAutoOffset;
              final end = start + len - 1;
              pendingByteRange = 'bytes=$start-$end';
              byteRangeAutoOffset = end + 1;
            }
            continue;
          }
          if (nextLine.startsWith('#')) {
            if (nextLine.startsWith('#EXTINF:')) break;
            continue;
          }
          segUri = nextLine;
          i = j;
          break;
        }

        if (segUri != null && segUri.isNotEmpty) {
          final segUrl = HlsUrlResolver.resolve(segUri, currentUrl);
          final taskIndex = tasks.length;
          final segExt = initMap != null ? 'm4s' : 'ts';
          totalDuration += dur;
          tasks.add(
            _HlsSegmentTask(
              index: taskIndex,
              sequenceNumber: mediaSequence + taskIndex,
              isAudio: isAudio,
              url: segUrl,
              duration: dur,
              fileName: '$prefix${taskIndex.toString().padLeft(4, '0')}.$segExt',
              keyUrl: activeKeyUrl,
              ivHex: activeIvHex,
              byteRangeHeader: pendingByteRange,
              hasDiscontinuity: pendingDiscontinuity,
            ),
          );
          pendingByteRange = null;
          pendingDiscontinuity = false;
        }
      }
    }

    return _ParsedMediaPlaylist(
      finalPlaylistUrl: currentUrl,
      tasks: tasks,
      initMap: initMap,
      totalDurationSeconds: totalDuration,
    );
  }

  /// Resolves an AES key URI correctly against media playlist or master playlist
  String _resolveKeyUrl(String uriRaw, String playlistUrl, String masterUrl) {
    final base = playlistUrl.isNotEmpty ? playlistUrl : masterUrl;
    return HlsUrlResolver.resolve(uriRaw, base);
  }

  /// Downloads AES-128 16-byte decryption key with automatic fallback to primary origin
  Future<Uint8List> _downloadKeyBytes(
    String primaryUrl,
    CancelToken? cancelToken, [
    Map<String, String>? headers,
  ]) async {
    final candidateUrls = <String>[
      primaryUrl,
      if (primaryUrl.contains('/storage/enc.key') &&
          !primaryUrl.startsWith('https://vixsrc.to'))
        'https://vixsrc.to/storage/enc.key',
      if (primaryUrl.contains('?')) primaryUrl.split('?').first,
    ];

    for (final url in candidateUrls) {
      try {
        final effectiveHeaders =
            ScraperApiService.inferVideoHeaders(url, headers) ?? headers;
        final res = await _dio.get<List<int>>(
          url,
          options: Options(
            responseType: ResponseType.bytes,
            headers: effectiveHeaders,
          ),
          cancelToken: cancelToken,
        );
        if (res.data != null && res.data!.length == 16) {
          return Uint8List.fromList(res.data!);
        }
      } catch (e) {
        debugPrint(
          '[VideoDownloadService] Key fetch attempt note for $url: $e',
        );
      }
    }
    throw Exception('Gagal mengunduh kunci dekripsi AES-128 ($primaryUrl).');
  }
}
