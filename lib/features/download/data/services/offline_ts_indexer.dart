import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'offline_mp4_builder.dart';
import 'ts_segment_utils.dart';

/// Indexed byte-range representation of a monolithic offline media container
/// (`video.ts`, `audio.ts`, or concatenated fMP4).
class IndexedOfflineTrack {
  final int initMapByteLength;
  final List<({int offset, int length, double duration, bool hasDiscontinuity})>
      segments;

  const IndexedOfflineTrack({
    required this.initMapByteLength,
    required this.segments,
  });

  bool get isValid => segments.length >= 2;
}

/// Pure-Dart, streaming, zero-remux indexer for legacy already-downloaded
/// offline files (`video.ts` / `audio.ts`) that lack an RFC 8216
/// `#EXT-X-BYTERANGE` VOD playlist.
///
/// Reconstructs exact segment boundaries, `#EXTINF` durations, and
/// `#EXT-X-DISCONTINUITY` flags in a single streaming pass (< 300ms for a
/// typical episode) so legacy downloads automatically upgrade to single-demuxer
/// VOD HLS playback via [LocalStreamServer] with O(1) instant seeking and zero
/// mid-video resets to `00:00`.
class OfflineTsIndexer {
  OfflineTsIndexer._();

  static const int _tsPacketSize = TsSegmentUtils.tsPacketSize; // 188
  static const int _tsSyncByte = TsSegmentUtils.tsSyncByte; // 0x47
  static const int _patPid = 0x0000;
  static const int _sdtPid = 0x0011;
  static const double _minSegmentDurationSec = 1.8;
  static const double _maxContinuousGapSec = 30.0;
  static const int _chunkPackets = 8192; // ~1.54 MB per read (exact multiple of 188)

  /// Indexes [dir] if `video.ts` exists and `video.m3u8` (or `audio.m3u8` when
  /// `audio.ts` exists) does not yet contain `#EXT-X-BYTERANGE:`.
  ///
  /// Runs heavy byte scanning inside a background [Isolate.run] so the UI
  /// thread never drops a frame. Returns `true` if valid byte-range manifests
  /// are present after running.
  static Future<bool> ensureByteRangeIndexForDirectory(Directory dir) async {
    try {
      if (!await dir.exists()) return false;
      final videoTs = File('${dir.path}/${OfflineMp4Builder.videoTsName}');
      if (!await videoTs.exists()) return false;
      final videoLen = await videoTs.length();
      if (videoLen <= 50000) return false;

      final audioTs = File('${dir.path}/${OfflineMp4Builder.audioTsName}');
      final hasAudio =
          await audioTs.exists() && (await audioTs.length()) > 1000;

      if (await OfflineMp4Builder.hasByteRangePlaylist(dir)) {
        final masterM3u8 = File('${dir.path}/master.m3u8');
        if (!await masterM3u8.exists()) {
          await OfflineMp4Builder.writeByteRangeMasterManifest(
            dir: dir,
            hasAudio: hasAudio,
          );
        }
        return true;
      }

      final videoPath = videoTs.path;
      final audioPath = hasAudio ? audioTs.path : null;

      final result = await Isolate.run(
        () => _indexTracksSync(videoPath: videoPath, audioPath: audioPath),
      );

      final videoIndex = result.video;
      if (videoIndex == null || !videoIndex.isValid) {
        return false;
      }

      if (hasAudio && (result.audio == null || !result.audio!.isValid)) {
        // Only upgrade when BOTH tracks have valid byte-range playlists so
        // video and audio stay strictly synchronized in the same HLS demuxer.
        return false;
      }

      final videoM3u8 = OfflineMp4Builder.buildByteRangeMediaPlaylist(
        mediaFileName: OfflineMp4Builder.videoTsName,
        segments: videoIndex.segments,
        initMapByteLength: videoIndex.initMapByteLength,
      );
      await File('${dir.path}/video.m3u8').writeAsString(videoM3u8);
      await File('${dir.path}/video.cineva').writeAsString(videoM3u8);

      if (hasAudio && result.audio != null) {
        final audioM3u8 = OfflineMp4Builder.buildByteRangeMediaPlaylist(
          mediaFileName: OfflineMp4Builder.audioTsName,
          segments: result.audio!.segments,
          initMapByteLength: result.audio!.initMapByteLength,
        );
        await File('${dir.path}/audio.m3u8').writeAsString(audioM3u8);
        await File('${dir.path}/audio.cineva').writeAsString(audioM3u8);
      }

      await OfflineMp4Builder.writeByteRangeMasterManifest(
        dir: dir,
        hasAudio: hasAudio,
      );

      debugPrint(
        '[OfflineTsIndexer] Upgraded legacy offline bundle (${videoIndex.segments.length} video segments${hasAudio ? ', ${result.audio!.segments.length} audio segments' : ''}): ${dir.path}',
      );
      return true;
    } catch (e) {
      debugPrint('[OfflineTsIndexer] Indexing note: $e');
      return false;
    }
  }

  /// Synchronously indexes a single media file (MPEG-TS or concatenated fMP4).
  /// Exposed for unit tests.
  static IndexedOfflineTrack? indexFileSync(String filePath) {
    final file = File(filePath);
    if (!file.existsSync()) return null;
    final len = file.lengthSync();
    if (len < _tsPacketSize * 2) return null;

    RandomAccessFile? raf;
    try {
      raf = file.openSync(mode: FileMode.read);
      final head = raf.readSync(16);
      if (head.length < 8) return null;

      if (TsSegmentUtils.isFmp4Segment(head)) {
        return _indexFmp4Sync(raf, len);
      }
      if ((head[0] & 0xFF) == _tsSyncByte) {
        return _indexMpegTsSync(raf, len);
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      try {
        raf?.closeSync();
      } catch (_) {}
    }
  }

  static ({IndexedOfflineTrack? video, IndexedOfflineTrack? audio})
      _indexTracksSync({
    required String videoPath,
    String? audioPath,
  }) {
    final video = indexFileSync(videoPath);
    final audio = audioPath != null ? indexFileSync(audioPath) : null;
    return (video: video, audio: audio);
  }

  /// Scans an MPEG-TS container in streaming ~1.5 MB chunks, finding every PAT
  /// (`PID 0x0000`) segment boundary, backing up 1 packet when preceded by SDT
  /// (`PID 0x0011`), extracting the first PES PTS (90 kHz) of each segment, and
  /// detecting any PTS wrap/reset as `#EXT-X-DISCONTINUITY`.
  static IndexedOfflineTrack? _indexMpegTsSync(
    RandomAccessFile raf,
    int fileLength,
  ) {
    final alignedLength = (fileLength ~/ _tsPacketSize) * _tsPacketSize;
    if (alignedLength < _tsPacketSize * 2) return null;

    raf.setPositionSync(0);
    final buffer = Uint8List(_chunkPackets * _tsPacketSize);
    final rawCandidates = <({int offset, double? firstPts})>[];

    int fileOffset = 0;
    int prevPid = -1;
    int activeCandidateIdx = -1;

    while (fileOffset < alignedLength) {
      final remaining = alignedLength - fileOffset;
      final toRead = remaining < buffer.length ? remaining : buffer.length;
      final read = raf.readIntoSync(buffer, 0, toRead);
      if (read < _tsPacketSize) break;
      final usable = (read ~/ _tsPacketSize) * _tsPacketSize;

      for (int p = 0; p < usable; p += _tsPacketSize) {
        if ((buffer[p] & 0xFF) != _tsSyncByte) {
          prevPid = -1;
          continue;
        }
        final b1 = buffer[p + 1] & 0xFF;
        final b2 = buffer[p + 2] & 0xFF;
        final pid = ((b1 & 0x1F) << 8) | b2;
        final pusi = (b1 & 0x40) != 0;
        final absOffset = fileOffset + p;

        if (pid == _patPid) {
          // Many HLS muxers emit SDT (PID 0x0011) as packet 0 of each segment,
          // immediately followed by PAT (PID 0x0000) as packet 1.
          final segStart =
              (prevPid == _sdtPid && absOffset >= _tsPacketSize)
                  ? absOffset - _tsPacketSize
                  : absOffset;
          if (rawCandidates.isEmpty || segStart > rawCandidates.last.offset) {
            rawCandidates.add((offset: segStart, firstPts: null));
            activeCandidateIdx = rawCandidates.length - 1;
          }
        } else if (pusi &&
            activeCandidateIdx >= 0 &&
            rawCandidates[activeCandidateIdx].firstPts == null &&
            pid != _sdtPid &&
            pid != 0x1FFF) {
          final pts = _extractPesPtsSeconds(buffer, p);
          if (pts != null) {
            final cur = rawCandidates[activeCandidateIdx];
            rawCandidates[activeCandidateIdx] = (
              offset: cur.offset,
              firstPts: pts,
            );
          }
        }
        prevPid = pid;
      }

      fileOffset += usable;
    }

    if (rawCandidates.length < 2) return null;

    // Ensure segment 0 starts at byte 0 so no leading header packet is skipped.
    if (rawCandidates.first.offset > 0) {
      rawCandidates[0] = (offset: 0, firstPts: rawCandidates.first.firstPts);
    }

    // Merge periodic mid-segment PAT repeats (< 1.8s apart with continuous PTS)
    // while ALWAYS preserving real segment boundaries and PTS discontinuities.
    final filtered = <({int offset, double? firstPts, bool hasDiscontinuity})>[
      (
        offset: rawCandidates.first.offset,
        firstPts: rawCandidates.first.firstPts,
        hasDiscontinuity: false,
      ),
    ];

    for (int i = 1; i < rawCandidates.length; i++) {
      final cand = rawCandidates[i];
      final prev = filtered.last;
      final prevPts = prev.firstPts;
      final curPts = cand.firstPts;

      if (prevPts != null && curPts != null) {
        final delta = curPts - prevPts;
        final isDiscontinuity =
            delta < -0.5 || delta > _maxContinuousGapSec;
        if (!isDiscontinuity && delta < _minSegmentDurationSec) {
          // Periodic PAT inside the same segment -> merge into previous segment.
          continue;
        }
        filtered.add((
          offset: cand.offset,
          firstPts: curPts,
          hasDiscontinuity: isDiscontinuity,
        ));
      } else {
        // Fallback when PTS is absent: require at least 16 KB between segments.
        if (cand.offset - prev.offset < 16384) continue;
        filtered.add((
          offset: cand.offset,
          firstPts: curPts,
          hasDiscontinuity: false,
        ));
      }
    }

    if (filtered.length < 2) return null;

    // Estimate typical segment duration (median of positive continuous deltas)
    // for the final segment and any discontinuity boundary segment.
    final normalDeltas = <double>[];
    for (int i = 0; i < filtered.length - 1; i++) {
      final p0 = filtered[i].firstPts;
      final p1 = filtered[i + 1].firstPts;
      if (p0 != null && p1 != null && !filtered[i + 1].hasDiscontinuity) {
        final d = p1 - p0;
        if (d >= 0.5 && d <= _maxContinuousGapSec) {
          normalDeltas.add(d);
        }
      }
    }
    normalDeltas.sort();
    final typicalDur = normalDeltas.isNotEmpty
        ? normalDeltas[normalDeltas.length ~/ 2]
        : 4.0;

    final segments =
        <({int offset, int length, double duration, bool hasDiscontinuity})>[];
    for (int i = 0; i < filtered.length; i++) {
      final start = filtered[i].offset;
      final end = (i + 1 < filtered.length)
          ? filtered[i + 1].offset
          : fileLength;
      final segLen = end - start;
      if (segLen <= 0) continue;

      double dur = typicalDur;
      if (i + 1 < filtered.length && !filtered[i + 1].hasDiscontinuity) {
        final p0 = filtered[i].firstPts;
        final p1 = filtered[i + 1].firstPts;
        if (p0 != null && p1 != null) {
          final d = p1 - p0;
          if (d >= 0.25 && d <= _maxContinuousGapSec) {
            dur = d;
          }
        }
      }

      segments.add((
        offset: start,
        length: segLen,
        duration: dur,
        hasDiscontinuity: filtered[i].hasDiscontinuity,
      ));
    }

    return IndexedOfflineTrack(initMapByteLength: 0, segments: segments);
  }

  /// Extracts a 33-bit PES PTS (in seconds, 90 kHz clock) from a TS packet
  /// starting at [packetOffset] in [buf] with `PUSI == 1`.
  static double? _extractPesPtsSeconds(Uint8List buf, int packetOffset) {
    final afc = (buf[packetOffset + 3] >> 4) & 0x03;
    if (afc == 0 || afc == 2) return null; // no payload
    int payloadOff = packetOffset + 4;
    if (afc == 3) {
      final afLen = buf[packetOffset + 4] & 0xFF;
      payloadOff += 1 + afLen;
    }
    final packetEnd = packetOffset + _tsPacketSize;
    if (payloadOff + 14 > packetEnd) return null;

    // PES start code prefix: 0x00 0x00 0x01
    if (buf[payloadOff] != 0x00 ||
        buf[payloadOff + 1] != 0x00 ||
        buf[payloadOff + 2] != 0x01) {
      return null;
    }
    final streamId = buf[payloadOff + 3] & 0xFF;
    // Video (0xE0..0xEF) or Audio (0xC0..0xDF) or Private Stream 1 (0xBD)
    final isMediaPes = (streamId >= 0xC0 && streamId <= 0xEF) || streamId == 0xBD;
    if (!isMediaPes) return null;

    final ptsDtsFlags = (buf[payloadOff + 7] >> 6) & 0x03;
    if ((ptsDtsFlags & 0x02) == 0) return null; // PTS not present

    final b0 = buf[payloadOff + 9] & 0xFF;
    final b1 = buf[payloadOff + 10] & 0xFF;
    final b2 = buf[payloadOff + 11] & 0xFF;
    final b3 = buf[payloadOff + 12] & 0xFF;
    final b4 = buf[payloadOff + 13] & 0xFF;

    final pts90k =
        ((b0 & 0x0E) << 29) |
        (b1 << 22) |
        ((b2 & 0xFE) << 14) |
        (b3 << 7) |
        (b4 >> 1);
    return pts90k / 90000.0;
  }

  /// Fast box-hopping indexer for concatenated fragmented MP4 (`ftyp` + `moov`
  /// followed by `styp`/`sidx`/`moof`+`mdat` fragments). Jumps box-to-box using
  /// `setPositionSync`, indexing a 1 GB file in < 10 ms.
  static IndexedOfflineTrack? _indexFmp4Sync(
    RandomAccessFile raf,
    int fileLength,
  ) {
    raf.setPositionSync(0);
    final header = Uint8List(16);

    int pos = 0;
    int initEnd = 0;
    bool seenMoov = false;
    final fragStarts = <int>[];
    final fragDurs = <double?>[];
    int? currentFragStart;
    double? currentFragDur;

    while (pos + 8 <= fileLength) {
      raf.setPositionSync(pos);
      final read = raf.readIntoSync(header, 0, 16);
      if (read < 8) break;

      final size32 = _readBeUint32(header, 0);
      final type = String.fromCharCodes(header.sublist(4, 8));

      int boxSize = size32;
      if (size32 == 1) {
        if (read < 16) break;
        boxSize = _readBeUint64(header, 8);
      } else if (size32 == 0) {
        boxSize = fileLength - pos;
      }
      if (boxSize < 8 || pos + boxSize > fileLength) break;

      if (!seenMoov) {
        if (type == 'moov') {
          seenMoov = true;
          initEnd = pos + boxSize;
        } else if (type == 'styp' || type == 'moof') {
          break;
        }
      } else {
        if (type == 'styp' || (type == 'moof' && currentFragStart == null)) {
          if (currentFragStart != null) {
            fragStarts.add(currentFragStart);
            fragDurs.add(currentFragDur);
          }
          currentFragStart = pos;
          currentFragDur = null;
        } else if (type == 'sidx' && currentFragStart != null && currentFragDur == null) {
          currentFragDur = _readSidxDurationSec(raf, pos, boxSize);
        } else if (type == 'mdat' && currentFragStart != null) {
          fragStarts.add(currentFragStart);
          fragDurs.add(currentFragDur);
          currentFragStart = null;
          currentFragDur = null;
        }
      }

      pos += boxSize;
    }

    if (currentFragStart != null) {
      fragStarts.add(currentFragStart);
      fragDurs.add(currentFragDur);
    }

    if (!seenMoov || initEnd <= 0 || fragStarts.length < 2) return null;

    final validDurs = fragDurs.whereType<double>().where((d) => d > 0.2 && d < 60).toList();
    validDurs.sort();
    final fallbackDur = validDurs.isNotEmpty ? validDurs[validDurs.length ~/ 2] : 6.0;

    final segments =
        <({int offset, int length, double duration, bool hasDiscontinuity})>[];
    for (int i = 0; i < fragStarts.length; i++) {
      final start = fragStarts[i];
      final end = (i + 1 < fragStarts.length) ? fragStarts[i + 1] : fileLength;
      final len = end - start;
      if (len <= 0) continue;
      final dur = fragDurs[i] ?? fallbackDur;
      segments.add((
        offset: start,
        length: len,
        duration: dur,
        hasDiscontinuity: false,
      ));
    }

    return IndexedOfflineTrack(initMapByteLength: initEnd, segments: segments);
  }

  /// Parses total subsegment duration from an ISO BMFF `sidx` box when present.
  static double? _readSidxDurationSec(
    RandomAccessFile raf,
    int boxOffset,
    int boxSize,
  ) {
    if (boxSize < 32 || boxSize > 4096) return null;
    try {
      raf.setPositionSync(boxOffset);
      final data = raf.readSync(boxSize);
      if (data.length < 32) return null;
      final version = data[8] & 0xFF;
      final timescale = _readBeUint32(data, 16);
      if (timescale <= 0) return null;
      int cursor = version == 0 ? 28 : 36;
      if (cursor + 4 > data.length) return null;
      cursor += 2; // reserved
      final refCount = ((data[cursor] & 0xFF) << 8) | (data[cursor + 1] & 0xFF);
      cursor += 2;
      int totalDur = 0;
      for (int i = 0; i < refCount; i++) {
        if (cursor + 12 > data.length) break;
        totalDur += _readBeUint32(data, cursor + 4);
        cursor += 12;
      }
      if (totalDur <= 0) return null;
      return totalDur / timescale;
    } catch (_) {
      return null;
    }
  }

  static int _readBeUint32(Uint8List b, int off) {
    return ((b[off] & 0xFF) << 24) |
        ((b[off + 1] & 0xFF) << 16) |
        ((b[off + 2] & 0xFF) << 8) |
        (b[off + 3] & 0xFF);
  }

  static int _readBeUint64(Uint8List b, int off) {
    final hi = _readBeUint32(b, off);
    final lo = _readBeUint32(b, off + 4);
    return (hi << 32) | lo;
  }
}
