import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:cineva/features/download/data/services/download_subtitle_pipeline.dart';
import 'package:cineva/features/download/data/services/local_stream_server.dart';
import 'package:cineva/features/download/data/services/offline_mp4_builder.dart';
import 'package:cineva/features/download/data/services/offline_ts_indexer.dart';
import 'package:cineva/features/download/data/services/native_media_muxer.dart';
import 'package:cineva/features/download/data/services/ts_segment_utils.dart';
import 'package:cineva/features/download/data/services/video_download_service.dart';
import 'package:cineva/features/player/data/models/provider_stream_models.dart';
import 'package:cineva/features/player/data/services/provider_loader_service.dart';
import 'package:cineva/features/player/data/services/subtitle_service.dart';

class _FakeFailoverProviderLoader extends ProviderLoaderService {
  final List<VideoProvider> providers;
  final Map<String, ProviderLoadResult> responses;

  _FakeFailoverProviderLoader({
    required this.providers,
    required this.responses,
  });

  @override
  Future<List<VideoProvider>> getAvailableProviders({bool forceRefresh = false}) async {
    return providers;
  }

  @override
  Future<ProviderLoadResult> loadFromProvider({
    required VideoProvider provider,
    required int tmdbId,
    int? season,
    int? episode,
  }) async {
    return responses[provider.codeName] ??
        const ProviderLoadResult(errorMessage: 'Not found');
  }
}

void main() {
  group('Offline Media & Playback Perfection Tests', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('cineva_offline_test_');
    });

    tearDown(() async {
      try {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      } catch (_) {}
    });

    test('NativeMediaProbe isPlayable requires only hasVideo', () {
      const probeZeroDuration = NativeMediaProbe(
        durationMs: 0,
        hasVideo: true,
        hasAudio: true,
      );
      expect(probeZeroDuration.isPlayable, isTrue);

      const probeValid = NativeMediaProbe(
        durationMs: 7200000,
        hasVideo: true,
        hasAudio: true,
      );
      expect(probeValid.isPlayable, isTrue);

      const probeAudioOnly = NativeMediaProbe(
        durationMs: 50000,
        hasVideo: false,
        hasAudio: true,
      );
      expect(probeAudioOnly.isPlayable, isFalse);
    });

    test('OfflineMp4Builder.isValidMp4 rejects missing or tiny files', () async {
      final missingFile = File('${tempDir.path}/non_existent.mp4');
      expect(await OfflineMp4Builder.isValidMp4(missingFile), isFalse);

      final tinyFile = File('${tempDir.path}/tiny.mp4');
      await tinyFile.writeAsBytes(List.filled(100, 0));
      expect(await OfflineMp4Builder.isValidMp4(tinyFile), isFalse);
    });

    test('OfflineMp4Builder.findPlayableOfflineFile prioritizes video.mp4, then video.ts, then master.m3u8', () async {
      // 1. When empty, returns null
      expect(await OfflineMp4Builder.findPlayableOfflineFile(tempDir), isNull);

      // 2. When master.m3u8 exists
      final m3u8 = File('${tempDir.path}/master.m3u8');
      await m3u8.writeAsString('#EXTM3U\n');
      var playable = await OfflineMp4Builder.findPlayableOfflineFile(tempDir);
      expect(playable?.path, equals(m3u8.path));

      // 3. When video.ts exists with valid size (>50KB), it takes priority over master.m3u8
      final videoTs = File('${tempDir.path}/${OfflineMp4Builder.videoTsName}');
      await videoTs.writeAsBytes(List.filled(60000, 0x47)); // 0x47 is TS sync byte
      playable = await OfflineMp4Builder.findPlayableOfflineFile(tempDir);
      expect(playable?.path, equals(videoTs.path));

      // 4. Secondary audio detection
      expect(await OfflineMp4Builder.getSecondaryAudioFile(tempDir), isNull);
      final audioTs = File('${tempDir.path}/${OfflineMp4Builder.audioTsName}');
      await audioTs.writeAsBytes(List.filled(5000, 0x47));
      final detectedAudio = await OfflineMp4Builder.getSecondaryAudioFile(tempDir);
      expect(detectedAudio?.path, equals(audioTs.path));
    });

    test('expectedDurationUsFromPlaylist parses EXTINF correctly', () async {
      final playlist = File('${tempDir.path}/video.m3u8');
      await playlist.writeAsString('''
#EXTM3U
#EXT-X-VERSION:3
#EXTINF:6.000,
v_0000.ts
#EXTINF:6.000,
v_0001.ts
#EXTINF:4.500,
v_0002.ts
#EXT-X-ENDLIST
''');

      final durationUs = await OfflineMp4Builder.expectedDurationUsFromPlaylist(playlist);
      // 6.0 + 6.0 + 4.5 = 16.5 seconds = 16,500,000 microseconds
      expect(durationUs, equals(16500000));
    });

    test('OfflineMp4Builder generates RFC 8216 #EXT-X-BYTERANGE playlist preserving #EXT-X-DISCONTINUITY and prioritizes master.m3u8 for O(1) seek', () async {
      // Create 3 valid MPEG-TS segments (each 100 packets = 18,800 bytes => 56,400 bytes total > 50KB)
      Uint8List makeValidTsSegment(int fillByte) {
        final bytes = Uint8List(TsSegmentUtils.tsPacketSize * 100);
        for (int p = 0; p < 100; p++) {
          final off = p * TsSegmentUtils.tsPacketSize;
          bytes[off] = TsSegmentUtils.tsSyncByte;
          for (int k = 1; k < TsSegmentUtils.tsPacketSize; k++) {
            bytes[off + k] = fillByte;
          }
        }
        return bytes;
      }

      final seg0 = makeValidTsSegment(0x11);
      final seg1 = makeValidTsSegment(0x22);
      final seg2 = makeValidTsSegment(0x33);

      await File('${tempDir.path}/v_0000.ts').writeAsBytes(seg0);
      await File('${tempDir.path}/v_0001.ts').writeAsBytes(seg1);
      await File('${tempDir.path}/v_0002.ts').writeAsBytes(seg2);

      // Source playlist has a #EXT-X-DISCONTINUITY right before segment 2 (typical 30s/60s PTS reset!)
      await File('${tempDir.path}/video.m3u8').writeAsString('''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-TARGETDURATION:6
#EXTINF:6.000,
v_0000.ts
#EXTINF:6.000,
v_0001.ts
#EXT-X-DISCONTINUITY
#EXTINF:5.500,
v_0002.ts
#EXT-X-ENDLIST
''');

      final ok = await OfflineMp4Builder.build(
        dir: tempDir,
        expectedDurationUs: 17500000,
        deleteSegmentsOnSuccess: true,
        deleteSegmentsInBackground: false,
      );
      expect(ok, isTrue);

      // Raw segments cleaned up, single unified video.ts exists
      expect(await File('${tempDir.path}/v_0000.ts').exists(), isFalse);
      expect(await File('${tempDir.path}/video.ts').exists(), isTrue);

      // video.m3u8 is an exact RFC 8216 #EXT-X-BYTERANGE VOD playlist preserving #EXT-X-DISCONTINUITY!
      expect(await OfflineMp4Builder.hasByteRangePlaylist(tempDir), isTrue);
      final videoM3u8 = await File('${tempDir.path}/video.m3u8').readAsString();
      expect(videoM3u8, contains('#EXT-X-VERSION:4'));
      expect(videoM3u8, contains('#EXT-X-BYTERANGE:18800@0'));
      expect(videoM3u8, contains('#EXT-X-BYTERANGE:18800@18800'));
      expect(videoM3u8, contains('#EXT-X-DISCONTINUITY'));
      expect(videoM3u8, contains('#EXT-X-BYTERANGE:18800@37600'));

      // findPlayableOfflineFile MUST select master.m3u8 (so LocalStreamServer serves byte-range VOD)
      final playable = await OfflineMp4Builder.findPlayableOfflineFile(tempDir);
      expect(playable?.path, equals('${tempDir.path}/master.m3u8'));

      // Verify LocalStreamServer serves exact HTTP 206 byte ranges for segment 2 (seek target!)
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previousOverrides);

      final port = await LocalStreamServer.instance.start();
      expect(port, greaterThan(0));
      final url = LocalStreamServer.instance.getStreamUrl(
        dirPath: tempDir.path,
        fileName: 'video.ts',
        id: 'test_br_${tempDir.path.hashCode.abs()}',
      );
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=37600-56399');
      final res = await req.close();
      expect(res.statusCode, HttpStatus.partialContent);
      expect(
        res.headers.value(HttpHeaders.contentRangeHeader),
        'bytes 37600-56399/56400',
      );
      final body = BytesBuilder(copy: false);
      await for (final chunk in res) {
        body.add(chunk);
      }
      expect(body.takeBytes(), orderedEquals(seg2));
    });

    test('OfflineTsIndexer upgrades legacy MPEG-TS video.ts + audio.ts and detects PTS resets', () async {
      Uint8List makeTsPacket({
        required int pid,
        bool pusi = false,
        double? ptsSec,
      }) {
        final pkt = Uint8List(188);
        pkt[0] = 0x47;
        pkt[1] = (pusi ? 0x40 : 0x00) | ((pid >> 8) & 0x1F);
        pkt[2] = pid & 0xFF;
        pkt[3] = 0x10; // payload only
        if (ptsSec != null && pusi) {
          // PES header with video stream_id 0xE0 + 33-bit PTS (90kHz)
          pkt[4] = 0x00;
          pkt[5] = 0x00;
          pkt[6] = 0x01;
          pkt[7] = 0xE0;
          pkt[11] = 0x80; // PTS flag
          pkt[12] = 0x05; // header data length
          final pts = (ptsSec * 90000).round();
          pkt[13] = 0x21 | (((pts >> 30) & 0x07) << 1);
          pkt[14] = (pts >> 22) & 0xFF;
          pkt[15] = 0x01 | (((pts >> 15) & 0x7F) << 1);
          pkt[16] = (pts >> 7) & 0xFF;
          pkt[17] = 0x01 | ((pts & 0x7F) << 1);
        }
        return pkt;
      }

      Uint8List buildSyntheticTs(List<double> segmentPts) {
        final bb = BytesBuilder(copy: false);
        for (final pts in segmentPts) {
          bb.add(makeTsPacket(pid: 0x0011, pusi: true)); // SDT
          bb.add(makeTsPacket(pid: 0x0000, pusi: true)); // PAT
          bb.add(makeTsPacket(pid: 0x0100, pusi: true, ptsSec: pts)); // PES
          // Pad segment to 100 packets (18,800 bytes)
          for (int i = 0; i < 97; i++) {
            bb.add(makeTsPacket(pid: 0x0100));
          }
        }
        return bb.takeBytes();
      }

      // Segment 2 intentionally resets PTS back to 0.0s (simulating 30s/60s CDN PTS reset)
      final videoBytes = buildSyntheticTs([0.0, 4.0, 8.0, 0.0, 4.0]);
      final audioBytes = buildSyntheticTs([0.0, 4.0, 8.0, 12.0, 16.0]);
      await File('${tempDir.path}/video.ts').writeAsBytes(videoBytes);
      await File('${tempDir.path}/audio.ts').writeAsBytes(audioBytes);
      // Old dummy single-entry manifest (legacy download before fix)
      await File('${tempDir.path}/video.m3u8').writeAsString(
        '#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:7200\n#EXTINF:7200.0,\nvideo.ts\n#EXT-X-ENDLIST\n',
      );

      final upgraded = await OfflineTsIndexer.ensureByteRangeIndexForDirectory(tempDir);
      expect(upgraded, isTrue);
      expect(await OfflineMp4Builder.hasByteRangePlaylist(tempDir), isTrue);

      final vM3u8 = await File('${tempDir.path}/video.m3u8').readAsString();
      final aM3u8 = await File('${tempDir.path}/audio.m3u8').readAsString();
      expect(vM3u8, contains('#EXT-X-BYTERANGE:18800@0'));
      expect(vM3u8, contains('#EXT-X-BYTERANGE:18800@56400'));
      expect(vM3u8, contains('#EXT-X-DISCONTINUITY'));
      expect(aM3u8, contains('#EXT-X-BYTERANGE:18800@0'));

      final playable = await OfflineMp4Builder.findPlayableOfflineFile(tempDir);
      expect(playable?.path, equals('${tempDir.path}/master.m3u8'));
    });

    test('OfflineTsIndexer indexes concatenated fMP4 boxes with exact init map and fragment ranges', () async {
      Uint8List makeBox(String fourCc, int totalSize) {
        final b = Uint8List(totalSize);
        b[0] = (totalSize >> 24) & 0xFF;
        b[1] = (totalSize >> 16) & 0xFF;
        b[2] = (totalSize >> 8) & 0xFF;
        b[3] = totalSize & 0xFF;
        for (int i = 0; i < 4; i++) {
          b[4 + i] = fourCc.codeUnitAt(i);
        }
        return b;
      }

      final bb = BytesBuilder(copy: false)
        ..add(makeBox('ftyp', 24))
        ..add(makeBox('moov', 200))
        // Fragment 0: styp(24) + moof(64) + mdat(30000) = 30088
        ..add(makeBox('styp', 24))
        ..add(makeBox('moof', 64))
        ..add(makeBox('mdat', 30000))
        // Fragment 1: styp(24) + moof(64) + mdat(32000) = 32088
        ..add(makeBox('styp', 24))
        ..add(makeBox('moof', 64))
        ..add(makeBox('mdat', 32000));

      final fmp4File = File('${tempDir.path}/video.ts');
      await fmp4File.writeAsBytes(bb.takeBytes());

      final idx = OfflineTsIndexer.indexFileSync(fmp4File.path);
      expect(idx, isNotNull);
      expect(idx!.initMapByteLength, equals(224));
      expect(idx.segments.length, equals(2));
      expect(idx.segments[0].offset, equals(224));
      expect(idx.segments[0].length, equals(30088));
      expect(idx.segments[1].offset, equals(224 + 30088));
      expect(idx.segments[1].length, equals(32088));
    });

    test('hasByteRangePlaylist requires audio.m3u8 byte-range when audio.ts exists', () async {
      await File('${tempDir.path}/video.ts').writeAsBytes(Uint8List(60000));
      await File('${tempDir.path}/audio.ts').writeAsBytes(Uint8List(10000));
      await File('${tempDir.path}/video.m3u8').writeAsString(
        '#EXTM3U\n#EXT-X-VERSION:4\n#EXTINF:4.000,\n#EXT-X-BYTERANGE:60000@0\nvideo.ts\n#EXT-X-ENDLIST\n',
      );
      // Missing audio.m3u8 byte-range -> must return false so audio is never orphaned
      expect(await OfflineMp4Builder.hasByteRangePlaylist(tempDir), isFalse);

      await File('${tempDir.path}/audio.m3u8').writeAsString(
        '#EXTM3U\n#EXT-X-VERSION:4\n#EXTINF:4.000,\n#EXT-X-BYTERANGE:10000@0\naudio.ts\n#EXT-X-ENDLIST\n',
      );
      expect(await OfflineMp4Builder.hasByteRangePlaylist(tempDir), isTrue);
    });

    test('VideoDownloadService auto-fails over when primary returns HTTP 500 and skips fake-WebP backup', () async {
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previousOverrides);

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      final validTs = Uint8List(188 * 100); // 18,800 bytes of valid MPEG-TS sync
      for (int i = 0; i < 100; i++) {
        validTs[i * 188] = 0x47;
      }
      final fakeWebp = Uint8List.fromList([
        0x52, 0x49, 0x46, 0x46, 0x40, 0x00, 0x00, 0x00, // RIFF....
        0x57, 0x45, 0x42, 0x50, 0x56, 0x50, 0x38, 0x58, // WEBPVP8X
        ...List<int>.filled(56, 0),
      ]);

      server.listen((req) async {
        final p = req.uri.path;
        if (p == '/broken_vix/master.m3u8') {
          req.response.statusCode = 200;
          req.response.write(
            '#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:4\n'
            '#EXTINF:4.000,\nseg0.ts\n#EXTINF:4.000,\nseg1.ts\n#EXTINF:4.000,\nseg2.ts\n#EXT-X-ENDLIST\n',
          );
        } else if (p == '/broken_vix/seg0.ts') {
          req.response.statusCode = 200;
          req.response.add(validTs);
        } else if (p == '/broken_vix/seg1.ts' || p == '/broken_vix/seg2.ts') {
          // Simulates VixSrc sc-u11-01 HTTP 500 on mid-episode segments
          req.response.statusCode = 500;
          req.response.write('Internal Server Error');
        } else if (p == '/fake_cinejoy/master.m3u8') {
          req.response.statusCode = 200;
          req.response.write(
            '#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:4\n'
            '#EXTINF:4.000,\nimg0.webp\n#EXTINF:4.000,\nimg1.webp\n#EXT-X-ENDLIST\n',
          );
        } else if (p.startsWith('/fake_cinejoy/')) {
          req.response.statusCode = 200;
          req.response.add(fakeWebp);
        } else if (p == '/healthy_movy/master.m3u8') {
          req.response.statusCode = 200;
          req.response.write(
            '#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:4\n'
            '#EXTINF:4.000,\nm0.ts\n#EXTINF:4.000,\nm1.ts\n#EXTINF:4.000,\nm2.ts\n#EXTINF:4.000,\nm3.ts\n#EXT-X-ENDLIST\n',
          );
        } else if (p.startsWith('/healthy_movy/')) {
          req.response.statusCode = 200;
          req.response.add(validTs);
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });

      final base = 'http://127.0.0.1:${server.port}';
      const fakeCinejoy = VideoProvider(
        fullName: 'Fake Cinejoy',
        alias: 'Abyssinia',
        codeName: 'scraper:cinejoy',
        type: VideoProviderType.scraperApi,
        apiId: 'cinejoy',
      );
      const healthyMovy = VideoProvider(
        fullName: 'Healthy Movy',
        alias: 'Zeila',
        codeName: 'scraper:movy',
        type: VideoProviderType.scraperApi,
        apiId: 'movy',
      );

      final loader = _FakeFailoverProviderLoader(
        providers: const [fakeCinejoy, healthyMovy],
        responses: {
          fakeCinejoy.codeName: ProviderLoadResult(
            success: true,
            providerName: fakeCinejoy.displayName,
            videoLinks: [
              RegularVideoLinks(
                url: '$base/fake_cinejoy/master.m3u8',
                quality: '1080p',
                isM3U8: true,
              ),
            ],
          ),
          healthyMovy.codeName: ProviderLoadResult(
            success: true,
            providerName: healthyMovy.displayName,
            videoLinks: [
              RegularVideoLinks(
                url: '$base/healthy_movy/master.m3u8',
                quality: '720p',
                isM3U8: true,
              ),
            ],
            subtitleLinks: [
              RegularSubtitleLinks(
                url: '$base/healthy_movy/en_cc.vtt',
                language: 'English [CC]',
              ),
              RegularSubtitleLinks(
                url: '$base/healthy_movy/en.vtt',
                language: 'English',
              ),
            ],
          ),
        },
      );

      final svc = VideoDownloadService(
        providerLoader: loader,
        useBackgroundIsolate: false,
      );

      final seenSpeeds = <String>[];
      DownloadFailoverSourceInfo? failoverInfo;
      await svc.downloadStream(
        streamUrl: '$base/broken_vix/master.m3u8',
        masterPlaylistUrl: '$base/broken_vix/master.m3u8',
        targetFilePath: '${tempDir.path}/master.m3u8',
        estimatedSizeBytes: 100000,
        preferredQuality: '720p',
        tmdbId: 201992,
        season: 1,
        episode: 16,
        onFailoverSourceSelected: (info) {
          failoverInfo = info;
        },
        onProgress: ({
          required int downloadedBytes,
          required int totalBytes,
          required double progress,
          required String speed,
        }) {
          seenSpeeds.add(speed);
        },
      );

      expect(seenSpeeds, contains('Beralih ke server cadangan...'));
      expect(failoverInfo, isNotNull);
      expect(failoverInfo!.masterPlaylistUrl, equals('$base/healthy_movy/master.m3u8'));
      expect(failoverInfo!.streamSubtitles.length, equals(2));

      final pickedBackupSub = DownloadSubtitlePipeline.pickBestSubtitleForBackup(
        failoverInfo!.streamSubtitles,
        preferredLang: 'id',
        targetTranslateLang: 'id',
      );
      expect(pickedBackupSub?.downloadUrl, equals('$base/healthy_movy/en_cc.vtt'));

      final videoTs = File('${tempDir.path}/video.ts');
      expect(await videoTs.exists(), isTrue);
      expect(await videoTs.length(), equals(validTs.length * 4));
      expect(await OfflineMp4Builder.hasByteRangePlaylist(tempDir), isTrue);
    });

    test('pickBestSubtitleForBackup picks native preferredLang first, otherwise prioritizes top CC/SDH for zero-delay auto-translation', () {
      final candidates = [
        SubtitleInfo(
          id: 'en_forced',
          language: 'en',
          languageName: 'English [Forced]',
          fileName: 'en_forced.vtt',
          downloadCount: 0,
          downloadUrl: 'https://backup/en_forced.vtt',
        ),
        SubtitleInfo(
          id: 'en_std',
          language: 'eng',
          languageName: 'English',
          fileName: 'en.vtt',
          downloadCount: 0,
          downloadUrl: 'https://backup/en.vtt',
        ),
        SubtitleInfo(
          id: 'en_cc',
          language: 'en',
          languageName: 'English [CC]',
          fileName: 'en_cc.vtt',
          downloadCount: 0,
          downloadUrl: 'https://backup/en_cc.vtt',
        ),
        SubtitleInfo(
          id: 'id_std',
          language: 'ind',
          languageName: 'Indonesian',
          fileName: 'id.vtt',
          downloadCount: 0,
          downloadUrl: 'https://backup/id.vtt',
        ),
      ];

      // 1. Primary language available natively -> pick it directly
      final pickId = DownloadSubtitlePipeline.pickBestSubtitleForBackup(
        candidates,
        preferredLang: 'id',
        targetTranslateLang: 'id',
      );
      expect(pickId?.id, equals('id_std'));

      // 2. Primary language missing -> prioritize top CC/SDH (avoiding partial Forced) for auto-translation
      final pickHiFallbackCc = DownloadSubtitlePipeline.pickBestSubtitleForBackup(
        candidates,
        preferredLang: 'hi',
        targetTranslateLang: 'hi',
      );
      expect(pickHiFallbackCc?.id, equals('en_cc'));
    });
  });
}
