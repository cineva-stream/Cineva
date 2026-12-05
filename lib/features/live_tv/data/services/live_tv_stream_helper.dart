import 'package:media_kit/media_kit.dart';

/// Pure, unit-testable streaming helpers for [LiveTvPlayerScreen]:
/// - Detects hosts with broken/incomplete TLS certificate chains requiring
///   local loopback HLS relay (`ott-balancer.tvri.go.id`).
/// - Rewrites HLS master & child `.m3u8` playlists through the loopback relay
///   and sorts `#EXT-X-STREAM-INF` variants highest-resolution/bandwidth first.
/// - Selects the highest-resolution [VideoTrack] for multi-bitrate live sports.
/// - Classifies fatal pre-playback network/DNS/TLS errors for fast failover.
class LiveTvStreamHelper {
  LiveTvStreamHelper._();

  static const Set<String> _tlsRelayHosts = {
    'ott-balancer.tvri.go.id',
  };

  /// Returns `true` when [url] targets a known broadcast host whose TLS chain
  /// fails FFmpeg/libmpv's strict verification on child HLS playlists/segments.
  static bool needsTlsRelay(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || uri.scheme.toLowerCase() != 'https') return false;
    final host = uri.host.toLowerCase();
    return _tlsRelayHosts.contains(host) || host.endsWith('.tvri.go.id');
  }

  /// Returns `true` if a Dart [HttpClient] `badCertificateCallback` should
  /// permit [host] for the scoped Live TV loopback HLS relay.
  static bool isAllowedTlsRelayHost(String host) {
    final lower = host.trim().toLowerCase();
    return _tlsRelayHosts.contains(lower) || lower.endsWith('.tvri.go.id');
  }

  /// Builds a loopback relay URL (`http://127.0.0.1:<port>/hls?url=...`) for [targetUrl].
  static String buildRelayUrl(int port, String targetUrl) {
    final encoded = Uri.encodeQueryComponent(targetUrl);
    return 'http://127.0.0.1:$port/hls?url=$encoded';
  }

  /// Rewrites relative/absolute URIs in an HLS master or media `.m3u8` playlist
  /// through the local loopback relay (`http://127.0.0.1:<port>/hls?url=...`).
  ///
  /// When [playlistContent] is a master playlist containing `#EXT-X-STREAM-INF`
  /// entries, variants are reordered from **highest resolution/bandwidth first**
  /// so `libmpv` immediately opens the HD rendition instead of starting on 240p.
  static String rewriteHlsPlaylistForRelay({
    required String playlistContent,
    required String sourcePlaylistUrl,
    required int relayPort,
  }) {
    final baseUri = Uri.parse(sourcePlaylistUrl);
    final rawLines = playlistContent.replaceAll('\r\n', '\n').split('\n');

    String relayResolve(String rawRef) {
      final resolved = baseUri.resolve(rawRef.trim()).toString();
      return buildRelayUrl(relayPort, resolved);
    }

    String rewriteUriAttribute(String line) {
      return line.replaceAllMapped(RegExp(r'URI="([^"]+)"'), (m) {
        final rawUri = m.group(1) ?? '';
        if (rawUri.isEmpty) return m.group(0)!;
        return 'URI="${relayResolve(rawUri)}"';
      });
    }

    // Master playlist: sort `#EXT-X-STREAM-INF` variants highest quality first
    if (playlistContent.contains('#EXT-X-STREAM-INF:')) {
      final headerLines = <String>[];
      final variants = <({int score, String infLine, String uriLine})>[];

      var i = 0;
      while (i < rawLines.length) {
        final line = rawLines[i].trim();
        if (line.isEmpty) {
          i++;
          continue;
        }
        if (line.startsWith('#EXT-X-STREAM-INF:')) {
          String? uriLine;
          var next = i + 1;
          while (next < rawLines.length) {
            final candidate = rawLines[next].trim();
            if (candidate.isEmpty) {
              next++;
              continue;
            }
            if (!candidate.startsWith('#')) {
              uriLine = candidate;
            }
            break;
          }
          if (uriLine != null) {
            variants.add((
              score: _extractVariantScore(line),
              infLine: line,
              uriLine: relayResolve(uriLine),
            ));
            i = next + 1;
            continue;
          }
        }

        if (line.startsWith('#')) {
          headerLines.add(rewriteUriAttribute(line));
        } else {
          headerLines.add(relayResolve(line));
        }
        i++;
      }

      variants.sort((a, b) => b.score.compareTo(a.score));

      final out = StringBuffer();
      for (final h in headerLines) {
        out.writeln(h);
      }
      for (final v in variants) {
        out
          ..writeln(v.infLine)
          ..writeln(v.uriLine);
      }
      return out.toString();
    }

    // Media segment playlist: resolve all segment & `#EXT-X-MAP`/`#EXT-X-KEY` URIs
    final out = StringBuffer();
    for (final raw in rawLines) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#')) {
        out.writeln(rewriteUriAttribute(line));
      } else {
        out.writeln(relayResolve(line));
      }
    }
    return out.toString();
  }

  static int _extractVariantScore(String streamInfLine) {
    var height = 0;
    final resMatch = RegExp(r'RESOLUTION=\d+x(\d+)').firstMatch(streamInfLine);
    if (resMatch != null) {
      height = int.tryParse(resMatch.group(1) ?? '') ?? 0;
    }
    var bandwidth = 0;
    final bwMatch = RegExp(r'BANDWIDTH=(\d+)').firstMatch(streamInfLine);
    if (bwMatch != null) {
      bandwidth = int.tryParse(bwMatch.group(1) ?? '') ?? 0;
    }
    // Primary weight: vertical resolution (e.g. 1080 > 720 > 480), tie-breaker: bandwidth
    return (height * 100000000) + bandwidth;
  }

  /// Selects the highest-resolution real [VideoTrack] (excluding `auto` and `no`)
  /// from [tracks] so multi-bitrate live sports streams never stall on 144p/240p.
  static VideoTrack? selectHighestQualityVideoTrack(List<VideoTrack> tracks) {
    final realTracks = tracks.where((t) {
      final id = t.id.trim().toLowerCase();
      return id.isNotEmpty && id != 'auto' && id != 'no';
    }).toList();

    if (realTracks.length <= 1) return null;

    realTracks.sort((a, b) {
      final hCmp = (b.h ?? 0).compareTo(a.h ?? 0);
      if (hCmp != 0) return hCmp;
      final wCmp = (b.w ?? 0).compareTo(a.w ?? 0);
      if (wCmp != 0) return wCmp;
      return (b.bitrate ?? 0).compareTo(a.bitrate ?? 0);
    });

    final best = realTracks.first;
    // Only force a track switch when resolution or bitrate metadata is known
    if ((best.h ?? 0) <= 0 && (best.bitrate ?? 0) <= 0) return null;
    return best;
  }

  /// Returns `true` when an `mpv` error before confirmed video playback indicates
  /// a fatal upstream failure (dead DNS, broken TLS cert, HTTP 4xx/5xx) that
  /// should trigger immediate source failover instead of waiting out the watchdog.
  static bool isFatalPrePlaybackError(String error) {
    if (error.trim().isEmpty) return false;
    final lower = error.toLowerCase();

    // Always fatal before playback is confirmed
    if (lower.contains('peer certificate failed verification') ||
        lower.contains('certificate verify failed') ||
        lower.contains('failed to resolve hostname') ||
        lower.contains('name or service not known') ||
        lower.contains('could not resolve host') ||
        lower.contains('http error 403') ||
        lower.contains('http error 404') ||
        lower.contains('http error 410') ||
        lower.contains('http error 502') ||
        lower.contains('http error 503') ||
        lower.contains('failed to recognize file format') ||
        lower.contains('no video or audio streams selected')) {
      return true;
    }

    // Transient decoder/network warnings should not prematurely abort buffering
    final isTransient =
        error.contains('Error decoding audio') ||
        error.contains('ffurl_read') ||
        error.contains('tcp:') ||
        error.contains('hls:') ||
        error.contains('non-existing') ||
        error.contains('header missing') ||
        error.contains('decode_slice_header') ||
        error.contains('Could not set AVOption');
    return !isTransient;
  }
}
