import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import '../../../../core/network/dio_client.dart';
import '../../../download/data/services/hls_url_resolver.dart';
import '../models/audio_dubbing_models.dart';
import '../models/provider_stream_models.dart';
import 'provider_loader_service.dart';

typedef HlsManifestFetcher = Future<String?> Function(
  String url,
  Map<String, String>? headers,
);

/// Result of a dubbing discovery pass across the active stream and alternate providers.
class DubbingDiscoveryResult {
  final List<HlsAudioRendition> activeStreamHlsRenditions;
  final List<DiscoveredAudioOption> alternateDubbingSources;

  const DubbingDiscoveryResult({
    this.activeStreamHlsRenditions = const [],
    this.alternateDubbingSources = const [],
  });
}

/// Discovers embedded multi-audio tracks, HLS `#EXT-X-MEDIA:TYPE=AUDIO` renditions,
/// and dubbed/dual-audio/multi-audio streams across Cineva's multi-provider cluster
/// for both Movies and TV Series.
class AudioDubbingDiscoveryService {
  final ProviderLoaderService _providerLoader;
  final HlsManifestFetcher _manifestFetcher;

  static const Set<String> _animeOnlyProviderIds = {
    'animekai',
    'animepahe',
    'anikoto',
    'animeyy',
  };

  /// Priority order for providers most likely to host multi-audio or dubbed streams.
  static const List<String> _dubbingPriorityOrder = [
    'vixsrc',
    '4khdhub',
    'movy',
    'reelix',
    'vidup',
    'cinejoy',
    'asiaflix',
    'kisskh',
    'atlantic',
    'aether',
    'animekai',
    'animepahe',
    'anikoto',
    'animeyy',
  ];

  AudioDubbingDiscoveryService({
    ProviderLoaderService? providerLoader,
    HlsManifestFetcher? manifestFetcher,
  }) : _providerLoader = providerLoader ?? ProviderLoaderService(),
       _manifestFetcher = manifestFetcher ?? _defaultManifestFetcher;

  static Future<String?> _defaultManifestFetcher(
    String url,
    Map<String, String>? headers,
  ) async {
    try {
      final response = await DioClient.streamClient
          .get<String>(
            url,
            options: Options(
              headers: headers,
              responseType: ResponseType.plain,
              sendTimeout: const Duration(seconds: 4),
              receiveTimeout: const Duration(seconds: 5),
            ),
          )
          .timeout(const Duration(seconds: 5));
      final body = response.data;
      if (response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300 &&
          body != null &&
          body.contains('#EXTM3U')) {
        return body;
      }
    } catch (_) {}
    return null;
  }

  /// Fetches and parses `#EXT-X-MEDIA:TYPE=AUDIO` renditions from a master HLS `.m3u8` URL.
  Future<List<HlsAudioRendition>> fetchHlsAudioRenditions(
    String playlistUrl, {
    Map<String, String>? headers,
  }) async {
    if (playlistUrl.trim().isEmpty) return const [];
    final lower = playlistUrl.toLowerCase();
    if (!lower.contains('.m3u8') && !lower.contains('playlist')) {
      return const [];
    }

    final content = await _manifestFetcher(playlistUrl, headers);
    if (content == null || !content.contains('#EXT-X-MEDIA:')) {
      return const [];
    }

    return AudioLanguageHelper.parseHlsAudioRenditions(
      content,
      masterPlaylistUrl: playlistUrl,
      resolveUrl: HlsUrlResolver.resolve,
    );
  }

  /// Builds normalized, deduplicated, and sorted instant audio options from
  /// `media_kit`'s live `tracks.audio` combined with any parsed HLS master audio renditions.
  List<DiscoveredAudioOption> buildEmbeddedAudioOptions({
    required List<AudioTrack> rawMediaKitTracks,
    List<HlsAudioRendition> activeHlsRenditions = const [],
    String? originalLanguage,
    String appLanguageCode = 'id',
  }) {
    final normOrig = AudioLanguageHelper.normalizeLanguageCode(
      originalLanguage,
    );
    final realTracks = AudioLanguageHelper.filterRealAudioTracks(
      rawMediaKitTracks,
    );
    final options = <DiscoveredAudioOption>[];
    final matchedRenditionIndices = <int>{};

    for (var i = 0; i < realTracks.length; i++) {
      final track = realTracks[i];
      var rawLabel = (track.title ?? '').trim();
      var langCode = AudioLanguageHelper.normalizeLanguageCode(
        track.language ?? track.title,
      );
      String? channels;

      // Enrich unnamed/unknown media_kit track from matching HLS master rendition
      HlsAudioRendition? matchedRendition;
      if (activeHlsRenditions.isNotEmpty) {
        for (var rIdx = 0; rIdx < activeHlsRenditions.length; rIdx++) {
          if (matchedRenditionIndices.contains(rIdx)) continue;
          final rend = activeHlsRenditions[rIdx];
          final rendLang = rend.normalizedLanguage;
          final sameLang = langCode != 'unknown' && rendLang == langCode;
          final sameName =
              rawLabel.isNotEmpty &&
              (rend.name?.trim().toLowerCase() == rawLabel.toLowerCase());
          if (sameLang || sameName) {
            matchedRendition = rend;
            matchedRenditionIndices.add(rIdx);
            break;
          }
        }
        // Fallback positional enrichment if track count equals rendition count
        if (matchedRendition == null &&
            realTracks.length == activeHlsRenditions.length &&
            !matchedRenditionIndices.contains(i)) {
          matchedRendition = activeHlsRenditions[i];
          matchedRenditionIndices.add(i);
        }
      }

      if (matchedRendition != null) {
        if (langCode == 'unknown') {
          langCode = matchedRendition.normalizedLanguage;
        }
        if (rawLabel.isEmpty && (matchedRendition.name ?? '').isNotEmpty) {
          rawLabel = matchedRendition.name!.trim();
        }
        channels = matchedRendition.channels;
      }

      // If still unknown and this is the only track, infer original language from TMDB
      if (langCode == 'unknown' &&
          realTracks.length == 1 &&
          normOrig != 'unknown') {
        langCode = normOrig;
      }

      final combinedMeta = '$rawLabel ${track.language ?? ''}';
      final isExplicitDub = AudioLanguageHelper.isExplicitDubText(combinedMeta);
      final isOriginal =
          !isExplicitDub &&
          normOrig != 'unknown' &&
          langCode == normOrig;
      final isDubbing =
          isExplicitDub ||
          (normOrig != 'unknown' &&
              langCode != 'unknown' &&
              langCode != normOrig);

      options.add(
        DiscoveredAudioOption(
          id: 'embedded:${track.id}',
          languageCode: langCode,
          rawLabel: rawLabel.isNotEmpty
              ? rawLabel
              : (track.language?.trim().isNotEmpty == true
                    ? track.language!.trim()
                    : 'Track ${track.id}'),
          sourceType: AudioTrackSourceType.embedded,
          isOriginal: isOriginal,
          isDubbing: isDubbing,
          channels: channels,
          embeddedTrack: track,
          hlsRendition: matchedRendition,
        ),
      );
    }

    // Include any external HLS `#EXT-X-MEDIA:TYPE=AUDIO` renditions with a URI
    // that libmpv hasn't exposed yet (can be attached via `audio-add`).
    for (var rIdx = 0; rIdx < activeHlsRenditions.length; rIdx++) {
      if (matchedRenditionIndices.contains(rIdx)) continue;
      final rend = activeHlsRenditions[rIdx];
      if (rend.uri == null || rend.uri!.isEmpty) continue;

      final langCode = rend.normalizedLanguage;
      final alreadyHasLang =
          langCode != 'unknown' &&
          options.any((o) => o.languageCode == langCode);
      if (alreadyHasLang) continue;

      final isExplicitDub = AudioLanguageHelper.isExplicitDubText(rend.name);
      final isOriginal =
          !isExplicitDub &&
          normOrig != 'unknown' &&
          langCode == normOrig;
      final isDubbing =
          isExplicitDub ||
          (normOrig != 'unknown' &&
              langCode != 'unknown' &&
              langCode != normOrig);

      options.add(
        DiscoveredAudioOption(
          id: 'hls:${rend.uri}',
          languageCode: langCode,
          rawLabel: rend.displaySeed,
          sourceType: AudioTrackSourceType.hlsRendition,
          isOriginal: isOriginal,
          isDubbing: isDubbing,
          channels: rend.channels,
          hlsRendition: rend,
        ),
      );
    }

    _sortOptions(
      options,
      originalLanguage: normOrig,
      appLanguageCode: appLanguageCode,
    );
    return options;
  }

  /// Extracts dubbed, dual-audio, or multi-audio stream options from a provider's video links.
  List<DiscoveredAudioOption> extractDubbedOptionsFromLinks({
    required VideoProvider provider,
    required List<RegularVideoLinks> links,
    String? originalLanguage,
    String? activeStreamUrl,
  }) {
    final normOrig = AudioLanguageHelper.normalizeLanguageCode(
      originalLanguage,
    );
    final results = <DiscoveredAudioOption>[];

    for (final link in links) {
      final url = link.url?.trim() ?? '';
      if (url.isEmpty) continue;
      if (activeStreamUrl != null && url == activeStreamUrl.trim()) {
        continue;
      }

      final combinedMeta = [
        if (link.language != null) link.language!,
        if (link.label != null) link.label!,
        if (link.server != null) link.server!,
        if (link.quality != null) link.quality!,
      ].join(' ');

      final isDual = AudioLanguageHelper.isDualAudioText(combinedMeta);
      final isMulti = AudioLanguageHelper.isMultiAudioText(combinedMeta);
      final isExplicitDub =
          link.isDub || AudioLanguageHelper.isExplicitDubText(combinedMeta);

      final langs = <String>{
        ...link.audioLanguages.where((c) => c != 'unknown'),
        ...AudioLanguageHelper.detectLanguagesFromText(combinedMeta),
        ...link.hlsAudioRenditions
            .map((r) => r.normalizedLanguage)
            .where((c) => c != 'unknown'),
      }.toList();

      // Determine non-original (dubbed) languages present in this link
      final dubbedLangs = langs
          .where((code) => normOrig == 'unknown' || code != normOrig)
          .toList();

      if (dubbedLangs.isNotEmpty) {
        for (final lang in dubbedLangs) {
          // If originalLanguage is unknown and the link has only 1 language without
          // explicit dub/dual/multi markers, skip to avoid false-positive dubbing tags
          if (normOrig == 'unknown' &&
              !isExplicitDub &&
              !isDual &&
              !isMulti &&
              langs.length <= 1) {
            continue;
          }
          results.add(
            DiscoveredAudioOption(
              id: 'provider:${provider.codeName}:$lang:${url.hashCode}',
              languageCode: lang,
              rawLabel: link.label ?? link.server ?? lang.toUpperCase(),
              sourceType: AudioTrackSourceType.dubbedProviderStream,
              isOriginal: false,
              isDubbing: true,
              isDualAudio: isDual,
              isMultiAudio: isMulti,
              providerName: provider.displayName,
              qualityLabel: link.quality,
              streamLink: link,
              provider: provider,
            ),
          );
        }
      } else if (isDual || isMulti || isExplicitDub) {
        // Explicit Dual/Multi/Dub link where the exact target language isn't named in text
        final langCode = langs.isNotEmpty ? langs.first : 'multi';
        results.add(
          DiscoveredAudioOption(
            id: 'provider:${provider.codeName}:$langCode:${url.hashCode}',
            languageCode: langCode,
            rawLabel: link.label ?? link.server ?? provider.displayName,
            sourceType: AudioTrackSourceType.dubbedProviderStream,
            isOriginal: false,
            isDubbing: true,
            isDualAudio: isDual,
            isMultiAudio: isMulti || (!isDual && langCode == 'multi'),
            providerName: provider.displayName,
            qualityLabel: link.quality,
            streamLink: link,
            provider: provider,
          ),
        );
      }
    }

    return results;
  }

  /// Runs a bounded, asynchronous dubbing discovery pass across:
  /// 1. The active stream's HLS master playlist (`#EXT-X-MEDIA:TYPE=AUDIO`),
  /// 2. Alternate links already returned by the active provider, and
  /// 3. Top candidate providers in Cineva's multi-provider cluster.
  Future<DubbingDiscoveryResult> discoverDubbing({
    required int tmdbId,
    int? season,
    int? episode,
    String? originalLanguage,
    String appLanguageCode = 'id',
    VideoProvider? activeProvider,
    String? activeStreamUrl,
    Map<String, String>? activeStreamHeaders,
    List<RegularVideoLinks> activeProviderLinks = const [],
    List<HlsAudioRendition> knownActiveRenditions = const [],
    bool? isAnime,
    bool Function()? isCancelled,
    int maxProvidersToScan = 6,
  }) async {
    final normOrig = AudioLanguageHelper.normalizeLanguageCode(
      originalLanguage,
    );

    // 1. Ensure active HLS master playlist renditions are parsed
    var activeRenditions = List<HlsAudioRendition>.from(knownActiveRenditions);
    if (activeRenditions.isEmpty &&
        activeStreamUrl != null &&
        activeStreamUrl.isNotEmpty) {
      if (isCancelled?.call() == true) {
        return const DubbingDiscoveryResult();
      }
      activeRenditions = await fetchHlsAudioRenditions(
        activeStreamUrl,
        headers: activeStreamHeaders,
      );
    }

    final discovered = <DiscoveredAudioOption>[];

    // 2. Inspect alternate links already returned by the active provider
    if (activeProvider != null && activeProviderLinks.isNotEmpty) {
      discovered.addAll(
        extractDubbedOptionsFromLinks(
          provider: activeProvider,
          links: activeProviderLinks,
          originalLanguage: normOrig,
          activeStreamUrl: activeStreamUrl,
        ),
      );
    }

    if (isCancelled?.call() == true || tmdbId <= 0) {
      return DubbingDiscoveryResult(
        activeStreamHlsRenditions: activeRenditions,
        alternateDubbingSources: _dedupeAndSortAlternates(
          discovered,
          originalLanguage: normOrig,
          appLanguageCode: appLanguageCode,
        ),
      );
    }

    // 3. Probe top candidate providers in small parallel batches (3 at a time)
    List<VideoProvider> allProviders;
    try {
      allProviders = await _providerLoader.getAvailableProviders();
    } catch (e) {
      debugPrint('[AudioDubbingDiscovery] Provider list error: $e');
      allProviders = const [];
    }

    final allowAnimeScrapers = isAnime == true || normOrig == 'ja';
    final candidates = allProviders.where((p) {
      if (activeProvider != null && p.codeName == activeProvider.codeName) {
        return false;
      }
      if (p.apiId == 'moviepire') return false;
      if (!allowAnimeScrapers &&
          p.apiId != null &&
          _animeOnlyProviderIds.contains(p.apiId)) {
        return false;
      }
      return true;
    }).toList();

    candidates.sort((a, b) {
      final idxA = _dubbingPriorityOrder.indexOf(a.apiId ?? '');
      final idxB = _dubbingPriorityOrder.indexOf(b.apiId ?? '');
      final rankA = idxA >= 0 ? idxA : 999;
      final rankB = idxB >= 0 ? idxB : 999;
      return rankA.compareTo(rankB);
    });

    final toScan = candidates.take(maxProvidersToScan).toList();
    const batchSize = 3;

    for (var i = 0; i < toScan.length; i += batchSize) {
      if (isCancelled?.call() == true) break;
      final batch = toScan.skip(i).take(batchSize).toList();
      final batchResults = await Future.wait(
        batch.map(
          (provider) => _probeProviderForDubbing(
            provider: provider,
            tmdbId: tmdbId,
            season: season,
            episode: episode,
            originalLanguage: normOrig,
            activeStreamUrl: activeStreamUrl,
            isCancelled: isCancelled,
          ),
        ),
      );
      for (final opts in batchResults) {
        discovered.addAll(opts);
      }
    }

    return DubbingDiscoveryResult(
      activeStreamHlsRenditions: activeRenditions,
      alternateDubbingSources: _dedupeAndSortAlternates(
        discovered,
        originalLanguage: normOrig,
        appLanguageCode: appLanguageCode,
      ),
    );
  }

  Future<List<DiscoveredAudioOption>> _probeProviderForDubbing({
    required VideoProvider provider,
    required int tmdbId,
    int? season,
    int? episode,
    required String originalLanguage,
    String? activeStreamUrl,
    bool Function()? isCancelled,
  }) async {
    if (isCancelled?.call() == true) return const [];
    try {
      final result = await _providerLoader
          .loadFromProvider(
            provider: provider,
            tmdbId: tmdbId,
            season: season,
            episode: episode,
          )
          .timeout(const Duration(seconds: 6));

      if (!result.hasPlayableStreams || isCancelled?.call() == true) {
        return const [];
      }

      final links = result.videoLinks!;
      final found = extractDubbedOptionsFromLinks(
        provider: provider,
        links: links,
        originalLanguage: originalLanguage,
        activeStreamUrl: activeStreamUrl,
      );

      // If provider returned an HLS master link without pre-parsed renditions,
      // inspect its master playlist for `#EXT-X-MEDIA:TYPE=AUDIO` tracks.
      if (found.isEmpty && isCancelled?.call() != true) {
        final masterHls = links.where((l) {
          final url = l.url ?? '';
          return url.isNotEmpty &&
              (l.isM3U8 == true || url.toLowerCase().contains('.m3u8')) &&
              l.hlsAudioRenditions.isEmpty;
        }).firstOrNull;

        if (masterHls != null && masterHls.url != null) {
          final renditions = await fetchHlsAudioRenditions(
            masterHls.url!,
            headers: masterHls.headers,
          );
          if (renditions.length > 1) {
            masterHls.hlsAudioRenditions = renditions;
            return extractDubbedOptionsFromLinks(
              provider: provider,
              links: [masterHls],
              originalLanguage: originalLanguage,
              activeStreamUrl: activeStreamUrl,
            );
          }
        }
      }

      return found;
    } catch (e) {
      debugPrint(
        '[AudioDubbingDiscovery] Probe failed for ${provider.displayName}: $e',
      );
      return const [];
    }
  }

  List<DiscoveredAudioOption> _dedupeAndSortAlternates(
    List<DiscoveredAudioOption> options, {
    required String originalLanguage,
    required String appLanguageCode,
  }) {
    final deduped = <DiscoveredAudioOption>[];
    final seen = <String>{};

    for (final opt in options) {
      final key =
          '${opt.languageCode}|${opt.provider?.codeName ?? opt.providerName ?? ''}|${opt.isDualAudio}|${opt.isMultiAudio}';
      if (seen.add(key)) {
        deduped.add(opt);
      }
    }

    _sortOptions(
      deduped,
      originalLanguage: originalLanguage,
      appLanguageCode: appLanguageCode,
    );
    return deduped;
  }

  void _sortOptions(
    List<DiscoveredAudioOption> options, {
    required String originalLanguage,
    required String appLanguageCode,
  }) {
    final normApp = AudioLanguageHelper.normalizeLanguageCode(appLanguageCode);

    int rank(DiscoveredAudioOption opt) {
      if (opt.isOriginal) return 0;
      if (opt.languageCode == normApp) return 1;
      if (opt.languageCode == 'id') return 2;
      if (opt.languageCode == 'en') return 3;
      if (opt.languageCode == 'hi') return 4;
      if (opt.languageCode == 'multi') return 90;
      if (opt.languageCode == 'unknown') return 99;
      return 10;
    }

    options.sort((a, b) {
      final rankCmp = rank(a).compareTo(rank(b));
      if (rankCmp != 0) return rankCmp;
      return a.languageCode.compareTo(b.languageCode);
    });
  }
}
