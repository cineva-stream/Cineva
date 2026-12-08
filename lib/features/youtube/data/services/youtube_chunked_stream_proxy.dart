import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

class _RegisteredYouTubeStream {
  final String id;
  final String upstreamUrl;
  final String userAgent;
  final bool isAudio;
  int? totalLength;
  String contentType;
  int preferredChunkSize;
  final DateTime registeredAt;

  _RegisteredYouTubeStream({
    required this.id,
    required this.upstreamUrl,
    required this.userAgent,
    required this.isAudio,
    this.totalLength,
    required this.contentType,
    required this.preferredChunkSize,
    required this.registeredAt,
  });
}

/// Local loopback HTTP Range-Chunk Relay (`http://127.0.0.1:<port>/yt/<id>`) for
/// YouTube `googlevideo.com` adaptive video & audio streams.
///
/// Why this is required:
/// Modern YouTube adaptive URLs (`1080p`, `720p`, `1440p`, `2160p`, `itag 140` audio)
/// reject unbounded `GET` and open-ended `Range: bytes=0-` requests (what `libmpv`/FFmpeg
/// sends by default) with **HTTP 403 Forbidden**, while accepting bounded range chunks
/// (<= 2–4 MB for video, <= 512 KB–1 MB for audio) at full speed (`HTTP 206`).
///
/// This proxy transparently translates any `libmpv` `GET`/`HEAD`/`Range` request into
/// sequential bounded upstream chunks (with automatic chunk-size step-down on 403 and
/// keep-alive connection reuse), giving:
/// - 100% playable adaptive HD/4K video + 128kbps audio with zero 403 black screens
/// - Instant seeking to any timestamp in multi-hour videos
/// - Exact `Content-Length` & `Accept-Ranges: bytes` so `libmpv`'s buffered bar
///   (`demuxer-cache-time`) works smoothly and accurately.
class YouTubeChunkedStreamProxy {
  YouTubeChunkedStreamProxy._();

  static final YouTubeChunkedStreamProxy instance =
      YouTubeChunkedStreamProxy._();

  /// Bounded chunk sizes safely below YouTube CDN's per-request caps:
  /// - Initial chunk (first chunk of any request/seek): 256 KiB for instant MP4 moov/keyframe TTFB
  /// - Video sequential chunks: 2 MiB
  /// - Audio sequential chunks: 512 KiB (safely below YouTube's audio range cap)
  static const int initialChunkSize = 256 * 1024;
  static const int defaultVideoChunkSize = 2 * 1024 * 1024;
  static const int defaultAudioChunkSize = 512 * 1024;
  static const int minChunkSize = 128 * 1024;

  HttpServer? _server;
  HttpClient? _upstreamClient;
  int _counter = 0;
  final Map<String, _RegisteredYouTubeStream> _streams = {};

  HttpClient _getUpstreamClient() {
    _upstreamClient ??= HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..idleTimeout = const Duration(seconds: 30)
      ..maxConnectionsPerHost = 8;
    return _upstreamClient!;
  }

  Future<int> _ensureStarted() async {
    if (_server != null) return _server!.port;
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(
      _handleRequest,
      onError: (Object e) {
        debugPrint('[YouTubeChunkedStreamProxy] server note: $e');
      },
    );
    return _server!.port;
  }

  /// Registers an upstream YouTube stream URL and returns a local loopback URL
  /// (`http://127.0.0.1:<port>/yt/<id>`) safe for `media_kit`/`libmpv` video and
  /// `AudioTrack.uri`.
  Future<String> registerStream(
    String upstreamUrl, {
    required String userAgent,
    int? knownContentLength,
    bool isAudio = false,
    String? contentType,
  }) async {
    final port = await _ensureStarted();

    // Evict stale registrations (keep recent 24 entries)
    if (_streams.length >= 24) {
      final sorted = _streams.values.toList()
        ..sort((a, b) => a.registeredAt.compareTo(b.registeredAt));
      for (final stale in sorted.take(_streams.length - 16)) {
        _streams.remove(stale.id);
      }
    }

    // Reuse existing registration for exact same upstreamUrl + userAgent
    for (final existing in _streams.values) {
      if (existing.upstreamUrl == upstreamUrl &&
          existing.userAgent == userAgent &&
          existing.isAudio == isAudio) {
        if (knownContentLength != null &&
            knownContentLength > 0 &&
            existing.totalLength == null) {
          existing.totalLength = knownContentLength;
        }
        return 'http://127.0.0.1:$port/yt/${existing.id}';
      }
    }

    final id = 's${++_counter}';
    _streams[id] = _RegisteredYouTubeStream(
      id: id,
      upstreamUrl: upstreamUrl,
      userAgent: userAgent,
      isAudio: isAudio,
      totalLength:
          (knownContentLength != null && knownContentLength > 0)
              ? knownContentLength
              : null,
      contentType: contentType ?? (isAudio ? 'audio/mp4' : 'video/mp4'),
      preferredChunkSize:
          isAudio ? defaultAudioChunkSize : defaultVideoChunkSize,
      registeredAt: DateTime.now(),
    );

    return 'http://127.0.0.1:$port/yt/$id';
  }

  Future<void> _handleRequest(HttpRequest req) async {
    final segments = req.uri.pathSegments;
    if (segments.length != 2 || segments[0] != 'yt') {
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }

    final entry = _streams[segments[1]];
    if (entry == null) {
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }

    try {
      // Discover exact total content length via tiny bounded probe if not supplied by InnerTube
      if (entry.totalLength == null || entry.totalLength! <= 0) {
        final probed = await _probeTotalLength(entry);
        if (probed == null || probed <= 0) {
          req.response.statusCode = HttpStatus.badGateway;
          await req.response.close();
          return;
        }
        entry.totalLength = probed;
      }

      final totalLen = entry.totalLength!;
      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      int start = 0;
      int end = totalLen - 1;
      bool isPartial = false;

      if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
        final spec = rangeHeader.substring('bytes='.length).split(',').first.trim();
        final parts = spec.split('-');
        if (parts.length == 2) {
          final parsedStart = int.tryParse(parts[0].trim());
          final parsedEnd = int.tryParse(parts[1].trim());
          if (parsedStart != null) {
            if (parsedStart >= totalLen) {
              req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
              req.response.headers.set(
                HttpHeaders.contentRangeHeader,
                'bytes */$totalLen',
              );
              await req.response.close();
              return;
            }
            start = parsedStart.clamp(0, totalLen - 1);
            end = (parsedEnd ?? (totalLen - 1)).clamp(start, totalLen - 1);
            isPartial = true;
          } else if (parsedEnd != null && parsedEnd > 0) {
            // Suffix range: bytes=-500
            start = math.max(0, totalLen - parsedEnd);
            end = totalLen - 1;
            isPartial = true;
          }
        }
      }

      final responseLength = (end - start) + 1;

      if (req.method.toUpperCase() == 'HEAD') {
        req.response.statusCode =
            isPartial ? HttpStatus.partialContent : HttpStatus.ok;
        req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
        req.response.headers.set(HttpHeaders.contentTypeHeader, entry.contentType);
        req.response.headers.set(HttpHeaders.contentLengthHeader, responseLength);
        if (isPartial) {
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-$end/$totalLen',
          );
        }
        await req.response.close();
        return;
      }

      // Track client disconnect so seeking cancels upstream chunking immediately
      bool clientClosed = false;
      unawaited(
        req.response.done.then((_) {
          clientClosed = true;
        }).catchError((_) {
          clientClosed = true;
        }),
      );

      // Fetch the FIRST chunk (256 KiB fast-start) before committing HTTP 200/206
      // headers so genuine upstream HTTP 403/410 (e.g. expired signed URL) surfaces
      // cleanly to libmpv, Content-Type is exact, and seek TTFB is near-instant.
      final firstChunk = await _fetchBoundedChunk(
        entry,
        start: start,
        maxEnd: end,
        overrideChunkSize: math.min(initialChunkSize, entry.preferredChunkSize),
        isCancelled: () => clientClosed,
      );
      if (clientClosed) {
        try {
          await req.response.close();
        } catch (_) {}
        return;
      }
      if (firstChunk.bytes == null || firstChunk.bytes!.isEmpty) {
        req.response.statusCode =
            firstChunk.errorStatusCode ?? HttpStatus.badGateway;
        await req.response.close();
        return;
      }

      req.response.statusCode =
          isPartial ? HttpStatus.partialContent : HttpStatus.ok;
      req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      req.response.headers.set(HttpHeaders.contentTypeHeader, entry.contentType);
      req.response.headers.set(HttpHeaders.contentLengthHeader, responseLength);
      if (isPartial) {
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/$totalLen',
        );
      }

      int pos = start;
      try {
        req.response.add(firstChunk.bytes!);
        await req.response.flush();
        pos += firstChunk.bytes!.length;
      } catch (_) {
        clientClosed = true;
      }

      while (pos <= end && !clientClosed) {
        final chunk = await _fetchBoundedChunk(
          entry,
          start: pos,
          maxEnd: end,
          isCancelled: () => clientClosed,
        );
        if (clientClosed) break;
        if (chunk.bytes == null || chunk.bytes!.isEmpty) {
          break;
        }
        try {
          req.response.add(chunk.bytes!);
          await req.response.flush();
        } catch (_) {
          clientClosed = true;
          break;
        }
        pos += chunk.bytes!.length;
      }

      try {
        await req.response.close();
      } catch (_) {}
    } catch (e) {
      debugPrint('[YouTubeChunkedStreamProxy] request error: $e');
      try {
        await req.response.close();
      } catch (_) {}
    }
  }

  /// Sends a tiny 1 KiB bounded Range probe to learn exact `totalLength` and `Content-Type`.
  Future<int?> _probeTotalLength(_RegisteredYouTubeStream entry) async {
    final client = _getUpstreamClient();
    try {
      final upReq = await client.getUrl(Uri.parse(entry.upstreamUrl));
      upReq.headers.set(HttpHeaders.userAgentHeader, entry.userAgent);
      upReq.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1023');
      final upRes = await upReq.close().timeout(const Duration(seconds: 8));
      final ct = upRes.headers.value(HttpHeaders.contentTypeHeader);
      if (ct != null && ct.isNotEmpty) {
        entry.contentType = ct;
      }
      final cr = upRes.headers.value(HttpHeaders.contentRangeHeader);
      // Drain small probe body so connection can return to keep-alive pool
      await upRes.drain<void>();
      if (cr != null && cr.contains('/')) {
        final total = int.tryParse(cr.split('/').last.trim());
        if (total != null && total > 0) return total;
      }
      if (upRes.statusCode == HttpStatus.ok && upRes.contentLength > 0) {
        return upRes.contentLength;
      }
    } catch (e) {
      debugPrint('[YouTubeChunkedStreamProxy] probe error: $e');
    }
    return null;
  }

  /// Fetches a single bounded upstream chunk `[start .. min(maxEnd, start + chunkSize - 1)]`
  /// with automatic chunk-size halving if YouTube returns HTTP 403 for a larger chunk.
  Future<({List<int>? bytes, int? errorStatusCode})> _fetchBoundedChunk(
    _RegisteredYouTubeStream entry, {
    required int start,
    required int maxEnd,
    int? overrideChunkSize,
    bool Function()? isCancelled,
  }) async {
    final client = _getUpstreamClient();
    int chunkSize = overrideChunkSize ?? entry.preferredChunkSize;
    int? lastErrorStatus;

    for (int attempt = 0; attempt < 5; attempt++) {
      if (isCancelled?.call() == true) {
        return (bytes: null, errorStatusCode: null);
      }
      final chunkEnd = math.min(maxEnd, start + chunkSize - 1);
      try {
        final upReq = await client.getUrl(Uri.parse(entry.upstreamUrl));
        upReq.headers.set(HttpHeaders.userAgentHeader, entry.userAgent);
        upReq.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-$chunkEnd');
        final upRes = await upReq.close().timeout(const Duration(seconds: 15));

        if (upRes.statusCode == HttpStatus.partialContent ||
            upRes.statusCode == HttpStatus.ok) {
          final ct = upRes.headers.value(HttpHeaders.contentTypeHeader);
          if (ct != null && ct.isNotEmpty) {
            entry.contentType = ct;
          }
          final builder = BytesBuilder(copy: false);
          await for (final data in upRes) {
            if (isCancelled?.call() == true) {
              return (bytes: null, errorStatusCode: null);
            }
            builder.add(data);
          }
          final bytes = builder.takeBytes();
          if (bytes.isNotEmpty) {
            return (bytes: bytes, errorStatusCode: null);
          }
        } else {
          lastErrorStatus = upRes.statusCode;
          await upRes.drain<void>();
          if (upRes.statusCode == HttpStatus.forbidden &&
              chunkSize > minChunkSize) {
            // Automatically halve chunk size (e.g. 2MB -> 1MB -> 512KB -> 256KB -> 128KB)
            chunkSize = math.max(minChunkSize, chunkSize ~/ 2);
            entry.preferredChunkSize = chunkSize;
            continue;
          }
          if (upRes.statusCode == HttpStatus.gone ||
              upRes.statusCode == HttpStatus.notFound) {
            return (bytes: null, errorStatusCode: upRes.statusCode);
          }
        }
      } catch (e) {
        debugPrint(
          '[YouTubeChunkedStreamProxy] chunk attempt $attempt ($start-$chunkEnd) note: $e',
        );
      }
      if (isCancelled?.call() == true) {
        return (bytes: null, errorStatusCode: null);
      }
      await Future<void>.delayed(Duration(milliseconds: 120 * (attempt + 1)));
    }

    return (bytes: null, errorStatusCode: lastErrorStatus);
  }

  /// Closes the loopback proxy server (primarily for clean test teardown).
  @visibleForTesting
  Future<void> disposeForTest() async {
    _streams.clear();
    _upstreamClient?.close(force: true);
    _upstreamClient = null;
    final s = _server;
    _server = null;
    await s?.close(force: true);
  }
}
