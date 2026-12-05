import 'package:cineva/features/live_tv/data/datasources/live_tv_channels_data.dart';
import 'package:cineva/features/live_tv/data/services/live_tv_stream_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

void main() {
  group('LiveTvStreamHelper', () {
    test('detects TVRI hosts requiring TLS loopback relay', () {
      expect(
        LiveTvStreamHelper.needsTlsRelay(
          'https://ott-balancer.tvri.go.id/live/eds/SportHD/hls/SportHD.m3u8',
        ),
        isTrue,
      );
      expect(
        LiveTvStreamHelper.needsTlsRelay(
          'https://ott-balancer.tvri.go.id/live/eds/TVRIWorld/hls/TVRIWorld.m3u8',
        ),
        isTrue,
      );
      expect(
        LiveTvStreamHelper.needsTlsRelay(
          'https://astatv.karaa.web.id/api/s/1053.m3u8',
        ),
        isFalse,
      );
      expect(
        LiveTvStreamHelper.isAllowedTlsRelayHost('ott-balancer.tvri.go.id'),
        isTrue,
      );
      expect(
        LiveTvStreamHelper.isAllowedTlsRelayHost('example.com'),
        isFalse,
      );
    });

    test('rewrites master HLS playlist through relay and sorts HD variants first', () {
      const master = '''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-STREAM-INF:BANDWIDTH=362603,RESOLUTION=426x240,FRAME-RATE=25.000
SportHD-240p.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=1855655,RESOLUTION=1280x720,FRAME-RATE=25.000
SportHD-720p.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=3021655,RESOLUTION=1920x1080,FRAME-RATE=25.000
SportHD-1080p.m3u8
''';

      final rewritten = LiveTvStreamHelper.rewriteHlsPlaylistForRelay(
        playlistContent: master,
        sourcePlaylistUrl:
            'https://ott-balancer.tvri.go.id/live/eds/SportHD/hls/SportHD.m3u8',
        relayPort: 45123,
      );

      final lines = rewritten
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();

      final streamInfLines = lines
          .where((l) => l.startsWith('#EXT-X-STREAM-INF:'))
          .toList();
      expect(streamInfLines.length, 3);
      expect(streamInfLines[0], contains('RESOLUTION=1920x1080'));
      expect(streamInfLines[1], contains('RESOLUTION=1280x720'));
      expect(streamInfLines[2], contains('RESOLUTION=426x240'));

      final relayUrls = lines
          .where((l) => l.startsWith('http://127.0.0.1:45123/hls?url='))
          .toList();
      expect(relayUrls.length, 3);
      expect(
        Uri.decodeQueryComponent(relayUrls[0].split('url=').last),
        'https://ott-balancer.tvri.go.id/live/eds/SportHD/hls/SportHD-1080p.m3u8',
      );
    });

    test('rewrites child media playlist relative ../ paths accurately', () {
      const child = '''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-TARGETDURATION:10
#EXTINF:10,
../_shared_abc/Nasional-seq=1.ts
''';

      final rewritten = LiveTvStreamHelper.rewriteHlsPlaylistForRelay(
        playlistContent: child,
        sourcePlaylistUrl:
            'https://ott-balancer.tvri.go.id/live/eds/Nasional/hls/Nasional-1080p.m3u8',
        relayPort: 45123,
      );

      final segLine = rewritten
          .split('\n')
          .map((l) => l.trim())
          .firstWhere((l) => l.startsWith('http://127.0.0.1:45123/hls?url='));
      expect(
        Uri.decodeQueryComponent(segLine.split('url=').last),
        'https://ott-balancer.tvri.go.id/live/eds/Nasional/_shared_abc/Nasional-seq=1.ts',
      );
    });

    test('selects highest resolution real VideoTrack and ignores auto/no', () {
      final best = LiveTvStreamHelper.selectHighestQualityVideoTrack([
        VideoTrack.auto(),
        VideoTrack.no(),
        VideoTrack('1', null, null, w: 426, h: 240, bitrate: 362000),
        VideoTrack('2', null, null, w: 1280, h: 720, bitrate: 1855000),
        VideoTrack('3', null, null, w: 1920, h: 1080, bitrate: 3021000),
      ]);

      expect(best, isNotNull);
      expect(best!.id, '3');
      expect(best.h, 1080);
    });

    test('classifies DNS/TLS errors as fatal pre-playback and keeps audio warnings transient', () {
      expect(
        LiveTvStreamHelper.isFatalPrePlaybackError(
          '[tls] Peer certificate failed verification',
        ),
        isTrue,
      );
      expect(
        LiveTvStreamHelper.isFatalPrePlaybackError(
          'Failed to resolve hostname vidio123.mikrofast.web.id',
        ),
        isTrue,
      );
      expect(
        LiveTvStreamHelper.isFatalPrePlaybackError(
          'Error decoding audio frame',
        ),
        isFalse,
      );
    });
  });

  group('LiveTvChannelsData verified HD upgrades', () {
    test('Indosiar, TVRI Nasional, TVRI Sport, and Moji do not rely on dead vidio123 host', () {
      final byId = {
        for (final ch in LiveTvChannelsData.defaultChannels) ch.id: ch,
      };

      for (final id in ['id_indosiar', 'id_tvri_nasional', 'id_tvri_sport', 'id_moji']) {
        final channel = byId[id];
        expect(channel, isNotNull, reason: 'Missing channel $id');
        expect(
          channel!.allStreamUrls.any((u) => u.contains('vidio123.mikrofast.web.id')),
          isFalse,
          reason: '$id should not reference dead vidio123 domain',
        );
      }

      // Indosiar primary uses verified fast 720p50 HD HLS stream
      expect(
        byId['id_indosiar']!.streamUrl,
        'https://astatv.karaa.web.id/api/s/1053.m3u8',
      );
      // TVRI Nasional primary uses verified live stream (not broken ott Nasional)
      expect(
        byId['id_tvri_nasional']!.streamUrl,
        'https://dsgtq5sngxkde.cloudfront.net/tvri/512.m3u8',
      );
    });

    test('beIN Sports 1-3 use HD streams and Soccer Channel uses real MNC Soccer Channel stream', () {
      final byId = {
        for (final ch in LiveTvChannelsData.defaultChannels) ch.id: ch,
      };

      for (final id in [
        'ch_bein_sports_1',
        'ch_bein_sports_2',
        'ch_bein_sports_3',
      ]) {
        final channel = byId[id];
        expect(channel, isNotNull, reason: 'Missing channel $id');
        expect(
          channel!.streamUrl.contains('dsgtq5sngxkde.cloudfront.net'),
          isFalse,
          reason: '$id primary stream must not use 160x90 CloudFront CDN',
        );
        expect(
          channel.fallbackStreamUrls.isNotEmpty,
          isTrue,
          reason: '$id must have HD fallback streams',
        );
      }

      // Soccer Channel must open the genuine MNC Soccer Channel (Vision+) feed,
      // never a mismatched foreign channel like Sportitalia Solocalcio.
      final soccer = byId['ch_soccer_channel'];
      expect(soccer, isNotNull);
      expect(
        soccer!.streamUrl,
        'https://dsgtq5sngxkde.cloudfront.net/soccer/index.m3u8',
      );
      expect(soccer.streamUrl.contains('7204'), isFalse);
    });
  });
}
