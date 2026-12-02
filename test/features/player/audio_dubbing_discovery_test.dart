import 'package:cineva/core/localization/app_language.dart';
import 'package:cineva/core/localization/app_strings.dart';
import 'package:cineva/features/download/data/services/hls_url_resolver.dart';
import 'package:cineva/features/player/data/models/audio_dubbing_models.dart';
import 'package:cineva/features/player/data/models/provider_stream_models.dart';
import 'package:cineva/features/player/data/services/audio_dubbing_discovery_service.dart';
import 'package:cineva/features/player/data/services/provider_loader_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

class _FakeProviderLoaderService extends ProviderLoaderService {
  final List<VideoProvider> providers;
  final Map<String, ProviderLoadResult> responses;

  _FakeProviderLoaderService({
    required this.providers,
    required this.responses,
  });

  @override
  Future<List<VideoProvider>> getAvailableProviders({
    bool forceRefresh = false,
  }) async {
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
        ProviderLoadResult(
          errorMessage: 'Not available',
          providerName: provider.displayName,
        );
  }
}

void main() {
  group('AudioLanguageHelper', () {
    test('normalizes ISO-639-1, ISO-639-2, BCP-47, and free-text labels', () {
      expect(AudioLanguageHelper.normalizeLanguageCode('ind'), 'id');
      expect(AudioLanguageHelper.normalizeLanguageCode('id-ID'), 'id');
      expect(AudioLanguageHelper.normalizeLanguageCode('Bahasa Indonesia'), 'id');
      expect(AudioLanguageHelper.normalizeLanguageCode('eng'), 'en');
      expect(AudioLanguageHelper.normalizeLanguageCode('en-US'), 'en');
      expect(AudioLanguageHelper.normalizeLanguageCode('hin'), 'hi');
      expect(AudioLanguageHelper.normalizeLanguageCode('jpn'), 'ja');
      expect(AudioLanguageHelper.normalizeLanguageCode('ita'), 'it');
      expect(AudioLanguageHelper.normalizeLanguageCode('Dual Audio'), 'multi');
      expect(AudioLanguageHelper.normalizeLanguageCode('und'), 'unknown');
      expect(AudioLanguageHelper.normalizeLanguageCode('auto'), 'unknown');
    });

    test('detects dubbed languages and flags from release/server labels', () {
      expect(
        AudioLanguageHelper.detectLanguagesFromText(
          '4KHDHub Hindi + English Dual Audio 1080p',
        ),
        containsAll(['hi', 'en']),
      );
      expect(
        AudioLanguageHelper.detectLanguagesFromText('Indo Dub 1080p'),
        ['id'],
      );
      expect(
        AudioLanguageHelper.detectLanguagesFromText('Sulih Suara 🇮🇩'),
        ['id'],
      );
      expect(AudioLanguageHelper.isExplicitDubText('Indo Dub 1080p'), isTrue);
      expect(
        AudioLanguageHelper.isDualAudioText('Hindi + Eng Dual Audio'),
        isTrue,
      );
      expect(
        AudioLanguageHelper.isMultiAudioText('Multi-Audio 1080p'),
        isTrue,
      );
    });

    test('filters out media_kit auto and no pseudo-tracks', () {
      final filtered = AudioLanguageHelper.filterRealAudioTracks([
        AudioTrack.auto(),
        AudioTrack.no(),
        AudioTrack('1', 'English', 'eng'),
        AudioTrack('2', 'Indonesian', 'ind'),
      ]);

      expect(filtered.length, 2);
      expect(filtered.map((t) => t.id), ['1', '2']);
    });

    test('parses #EXT-X-MEDIA:TYPE=AUDIO renditions with relative and absolute URIs', () {
      const playlist = '''
#EXTM3U
#EXT-X-VERSION:4
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="English",LANGUAGE="eng",DEFAULT=YES,AUTOSELECT=YES,CHANNELS="2",URI="audio/en.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="Bahasa Indonesia",LANGUAGE="ind",DEFAULT=NO,AUTOSELECT=NO,URI="https://cdn.example.com/audio/id.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="Hindi",LANGUAGE="hin",DEFAULT=NO,AUTOSELECT=NO,URI="audio/hi.m3u8"
#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="Indonesian",LANGUAGE="id",URI="subs/id.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=3500000,RESOLUTION=1920x1080,AUDIO="audio"
video/1080p.m3u8
''';

      final renditions = AudioLanguageHelper.parseHlsAudioRenditions(
        playlist,
        masterPlaylistUrl: 'https://stream.example.com/hls/master.m3u8',
        resolveUrl: HlsUrlResolver.resolve,
      );

      expect(renditions.length, 3);
      expect(renditions[0].normalizedLanguage, 'en');
      expect(renditions[0].isDefault, isTrue);
      expect(renditions[0].channels, '2');
      expect(
        renditions[0].uri,
        'https://stream.example.com/hls/audio/en.m3u8',
      );
      expect(renditions[1].normalizedLanguage, 'id');
      expect(renditions[1].uri, 'https://cdn.example.com/audio/id.m3u8');
      expect(renditions[2].normalizedLanguage, 'hi');
    });
  });

  group('RegularVideoLinks metadata parsing', () {
    test('extracts language, audioLanguages, and dub flags safely', () {
      final link = RegularVideoLinks.fromJson({
        'url': 'https://cdn.example.com/movie_indo.m3u8',
        'quality': '1080p',
        'server': 'Movy Indo Dub',
        'language': 'Indonesian',
        'audioLanguages': ['id', 'en'],
        'isDub': true,
      });

      expect(link.isM3U8, isTrue);
      expect(link.language, 'Indonesian');
      expect(link.isDub, isTrue);
      expect(link.audioLanguages, containsAll(['id', 'en']));
    });
  });

  group('AudioDubbingDiscoveryService', () {
    test('classifies Original vs Dubbing tracks and sorts Original then app language first', () {
      final service = AudioDubbingDiscoveryService(
        providerLoader: _FakeProviderLoaderService(
          providers: const [],
          responses: const {},
        ),
        manifestFetcher: (_, _) async => null,
      );

      final options = service.buildEmbeddedAudioOptions(
        rawMediaKitTracks: [
          AudioTrack.auto(),
          AudioTrack.no(),
          AudioTrack('1', 'Italian', 'ita'),
          AudioTrack('2', 'English', 'eng'),
          AudioTrack('3', 'Indonesian', 'ind'),
          AudioTrack('4', 'Hindi', 'hin'),
        ],
        originalLanguage: 'en',
        appLanguageCode: 'id',
      );

      expect(options.length, 4);
      expect(options[0].languageCode, 'en');
      expect(options[0].isOriginal, isTrue);
      expect(options[0].isDubbing, isFalse);

      expect(options[1].languageCode, 'id');
      expect(options[1].isDubbing, isTrue);

      expect(options[2].languageCode, 'hi');
      expect(options[2].isDubbing, isTrue);

      expect(options[3].languageCode, 'it');
      expect(options[3].isDubbing, isTrue);
    });

    test('discovers dubbed streams across active provider links, alternate providers, and HLS manifests', () async {
      const activeProvider = VideoProvider(
        fullName: 'VixSrc Direct',
        alias: 'VixSrc (FHD)',
        codeName: 'cineva_direct',
        type: VideoProviderType.directVixSrc,
        apiId: 'vixsrc',
      );
      const dubProvider = VideoProvider(
        fullName: '4KHDHub',
        alias: 'Gondar',
        codeName: 'scraper:4khdhub',
        type: VideoProviderType.scraperApi,
        apiId: '4khdhub',
      );
      const hlsMultiProvider = VideoProvider(
        fullName: 'Movy',
        alias: 'Zeila',
        codeName: 'scraper:movy',
        type: VideoProviderType.scraperApi,
        apiId: 'movy',
      );

      final fakeLoader = _FakeProviderLoaderService(
        providers: const [activeProvider, dubProvider, hlsMultiProvider],
        responses: {
          'scraper:4khdhub': ProviderLoadResult(
            success: true,
            providerName: '4KHDHub',
            videoLinks: [
              RegularVideoLinks(
                url: 'https://cdn.example.com/hindi_dual.m3u8',
                quality: '1080p',
                server: '4KHDHub Hindi + English Dual Audio',
                isM3U8: true,
              ),
            ],
          ),
          'scraper:movy': ProviderLoadResult(
            success: true,
            providerName: 'Movy',
            videoLinks: [
              RegularVideoLinks(
                url: 'https://cdn.example.com/movy_master.m3u8',
                quality: 'Auto',
                server: 'Movy Server 1',
                isM3U8: true,
              ),
            ],
          ),
        },
      );

      final service = AudioDubbingDiscoveryService(
        providerLoader: fakeLoader,
        manifestFetcher: (url, _) async {
          if (url.contains('movy_master.m3u8')) {
            return '''
#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="English",LANGUAGE="en",DEFAULT=YES,URI="en.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="Indonesian",LANGUAGE="id",DEFAULT=NO,URI="id.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=2000000,AUDIO="aud"
video.m3u8
''';
          }
          return null;
        },
      );

      final result = await service.discoverDubbing(
        tmdbId: 550,
        season: 1,
        episode: 1,
        originalLanguage: 'en',
        appLanguageCode: 'id',
        activeProvider: activeProvider,
        activeStreamUrl: 'https://vixsrc.to/playlist/550.m3u8',
        activeProviderLinks: [
          RegularVideoLinks(
            url: 'https://vixsrc.to/playlist/550.m3u8',
            quality: 'Auto',
            server: 'VixSrc Direct',
            isM3U8: true,
          ),
        ],
      );

      expect(result.alternateDubbingSources.length, 2);
      // App language ('id') should be prioritized first
      expect(result.alternateDubbingSources[0].languageCode, 'id');
      expect(result.alternateDubbingSources[0].providerName, 'Zeila');
      expect(result.alternateDubbingSources[1].languageCode, 'hi');
      expect(result.alternateDubbingSources[1].isDualAudio, isTrue);
    });
  });

  group('Trilingual Audio & Dubbing Localization (id, en, hi)', () {
    test('provides complete localized strings across Indonesian, English, and Hindi', () {
      const idStrings = AppStrings(AppLanguage.id);
      const enStrings = AppStrings(AppLanguage.en);
      const hiStrings = AppStrings(AppLanguage.hi);

      for (final s in [idStrings, enStrings, hiStrings]) {
        expect(s.playerAudioAndVolume, isNotEmpty);
        expect(s.playerVolume, isNotEmpty);
        expect(s.playerAudioDefaultTrack, isNotEmpty);
        expect(s.playerAudioActiveLabel, isNotEmpty);
        expect(s.playerAudioOriginalLabel, isNotEmpty);
        expect(s.playerAudioDubbingLabel, isNotEmpty);
        expect(s.playerAudioDualLabel, isNotEmpty);
        expect(s.playerAudioMultiLabel, isNotEmpty);
        expect(s.playerAudioEmbeddedSection, isNotEmpty);
        expect(s.playerAudioDubbingSourcesSection, isNotEmpty);
        expect(s.playerAudioScanningDubbing, isNotEmpty);
        expect(s.playerAudioRescanDubbing, isNotEmpty);
        expect(s.playerAudioOnlyOriginal, isNotEmpty);
        expect(s.playerAudioSwitchedToast('Indonesian'), isNotEmpty);
        expect(s.playerAudioSwitchingDubStream('Hindi'), isNotEmpty);
        expect(s.playerAudioSwitchFailed, isNotEmpty);
        expect(s.playerAudioDubbingFoundCount(2), isNotEmpty);
        expect(s.playerAudioLanguagesCount(3), isNotEmpty);
      }

      // Verify distinct Hindi translations
      expect(hiStrings.playerAudioAndVolume, 'ऑडियो और वॉल्यूम');
      expect(hiStrings.playerAudioActiveLabel, 'सक्रिय');
      expect(hiStrings.playerAudioOriginalLabel, 'मूल');
      expect(hiStrings.playerAudioDubbingLabel, 'डबिंग');

      const sampleOption = DiscoveredAudioOption(
        id: 'test:id',
        languageCode: 'id',
        rawLabel: 'Indonesian',
        sourceType: AudioTrackSourceType.embedded,
        isDubbing: true,
      );
      expect(sampleOption.localizedLabel(idStrings), 'Bahasa Indonesia (Dubbing)');
      expect(sampleOption.localizedLabel(enStrings), 'Indonesian (Dubbing)');
      expect(sampleOption.localizedLabel(hiStrings), 'इंडोनेशियाई (डबिंग)');
    });
  });
}
