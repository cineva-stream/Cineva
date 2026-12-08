import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../../../core/constants/content_preference.dart';
import '../../../../core/localization/app_language.dart';
import '../../domain/entities/youtube_models.dart';

/// Pure-Dart service that communicates with YouTube's official InnerTube API
/// (`/youtubei/v1/search`, `/youtubei/v1/next`, `/youtubei/v1/player`) to provide:
/// - Real-time YouTube video search & category feeds
/// - Direct ad-free `googlevideo.com` MP4 & M4A streams (100% Zero Ads)
/// - Full video descriptions, channel metadata, related videos, and viewer comments
class YouTubeInnerTubeService {
  YouTubeInnerTubeService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 12),
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
            ),
          );

  final Dio _dio;
  String _cachedVisitorData = '';

  static const String _baseUrl = 'https://www.youtube.com/youtubei/v1';
  static const String _webClientVersion = '2.20250214.01.00';
  static const String _mobileClientVersion = '20.03.02';
  static const String _visionOsClientVersion = '1.02';
  static const String _visionOsUserAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15';

  /// Ordered InnerTube player client chain used for stream extraction.
  ///
  /// `VISIONOS` (clientNameId 101) is primary because it returns direct `144p`–`2160p`
  /// adaptive video + `itag 140` 128kbps AAC audio WITHOUT YouTube's ~10 MB GVS
  /// PO-Token byte wall that cuts off `ANDROID` and `IOS` streams around minute ~2:00.
  static const List<String> defaultPlayerClientOrder = [
    'VISIONOS',
    'ANDROID',
    'IOS',
    'ANDROID_VR',
  ];

  static String _hlForLanguage(AppLanguage lang) {
    switch (lang) {
      case AppLanguage.id:
        return 'id';
      case AppLanguage.en:
        return 'en';
      case AppLanguage.hi:
        return 'hi';
    }
  }

  static String _glForPreference(
    ContentPreference pref,
    AppLanguage lang,
  ) {
    if (pref == ContentPreference.indonesia) return 'ID';
    if (pref == ContentPreference.bollywood) return 'IN';
    if (pref == ContentPreference.korea) return 'KR';
    if (pref == ContentPreference.japan || pref == ContentPreference.anime) {
      return 'JP';
    }
    if (pref == ContentPreference.hollywood) return 'US';
    switch (lang) {
      case AppLanguage.id:
        return 'ID';
      case AppLanguage.en:
        return 'US';
      case AppLanguage.hi:
        return 'IN';
    }
  }

  /// Builds a curated discovery search query for a YouTube Home category chip
  /// (`home`, `music`, `live`, `movies`, `gaming`, `sports`), tailored to the
  /// user's active [ContentPreference] and [AppLanguage].
  static String buildCategoryQuery(
    String categoryKey, {
    ContentPreference preference = ContentPreference.all,
    AppLanguage language = AppLanguage.id,
  }) {
    final isId =
        preference == ContentPreference.indonesia ||
        (preference == ContentPreference.all && language == AppLanguage.id);
    final isHi =
        preference == ContentPreference.bollywood ||
        (preference == ContentPreference.all && language == AppLanguage.hi);

    switch (categoryKey) {
      case 'music':
        if (isId) return 'Official Music Video Lagu Populer Indonesia Terbaru';
        if (isHi) return 'Bollywood Latest Official Music Video Songs HD';
        return 'Official Music Video Global Hits 4K';
      case 'live':
        if (isId) return 'Live Streaming Indonesia Berita Musik Olahraga';
        if (isHi) return 'Live Stream India News Music Cricket';
        return 'Live Stream News Sports Music Now';
      case 'movies':
        if (preference == ContentPreference.anime) {
          return 'Muse Indonesia Ani-One Anime Full Episode HD';
        }
        if (isId) return 'Official Trailer Film Bioskop Indonesia & Full Movie';
        if (isHi) return 'Bollywood Official Trailer & Full Movies HD';
        return 'Official Movie Trailers & Full Free Movies HD';
      case 'gaming':
        if (isId) return 'Gameplay Walkthrough Indonesia Full Game 4K';
        return 'Full Gameplay Walkthrough No Commentary 4K';
      case 'sports':
        if (isId) return 'Highlight Pertandingan Sepak Bola Resmi Terbaru';
        return 'Football Match Highlights Official HD';
      case 'home':
      default:
        if (preference == ContentPreference.anime) {
          return 'Anime Opening Trailer & Full Episode Resmi';
        }
        if (preference == ContentPreference.korea) {
          return 'K-Drama OST & Korean Variety Show Highlights';
        }
        if (isId) {
          return 'Video Trending Populer Indonesia Hari Ini';
        }
        if (isHi) {
          return 'Trending Videos India Today Popular';
        }
        return 'Trending Videos Today Viral Documentary & Entertainment';
    }
  }

  /// Parses localized or English YouTube view count strings (e.g. `"28M views"`,
  /// `"756K"`, `"3,4 jt x ditonton"`, `"850 rb x ditonton"`, `"1.2 crore"`,
  /// `"5.4 lakh"`, `"1.234.567 x ditonton"`) into an approximate integer count
  /// for FYP popularity ranking.
  static int parseApproximateViewCount(String raw) {
    final lower = raw.toLowerCase().trim();
    if (lower.isEmpty) return 0;

    double multiplier = 1.0;
    if (RegExp(r'\b(b|miliar|billion)\b').hasMatch(lower)) {
      multiplier = 1e9;
    } else if (RegExp(r'\b(crore|cr)\b').hasMatch(lower)) {
      multiplier = 1e7;
    } else if (RegExp(r'\b(m|jt|juta|million)\b').hasMatch(lower) ||
        RegExp(r'\d\s*m\b').hasMatch(lower)) {
      multiplier = 1e6;
    } else if (RegExp(r'\b(lakh|lac)\b').hasMatch(lower)) {
      multiplier = 1e5;
    } else if (RegExp(r'\b(k|rb|ribu|thousand)\b').hasMatch(lower) ||
        RegExp(r'\d\s*k\b').hasMatch(lower)) {
      multiplier = 1e3;
    }

    final numMatch = RegExp(r'(\d+(?:[.,]\d+)*)').firstMatch(lower);
    if (numMatch == null) return 0;
    final numToken = numMatch.group(1)!;

    if (multiplier > 1.0) {
      final normalized = numToken.replaceAll(',', '.');
      final val = double.tryParse(normalized) ?? 0.0;
      return (val * multiplier).round();
    }

    final digitsOnly = numToken.replaceAll(RegExp(r'[^0-9]'), '');
    return int.tryParse(digitsOnly) ?? 0;
  }

  /// Sorts a list of [YouTubeVideoItem]s by highest approximate view count first (FYP style).
  static List<YouTubeVideoItem> sortByHighestViewCount(
    Iterable<YouTubeVideoItem> items,
  ) {
    final list = List<YouTubeVideoItem>.from(items);
    list.sort((a, b) {
      final va = parseApproximateViewCount(a.viewCountText);
      final vb = parseApproximateViewCount(b.viewCountText);
      return vb.compareTo(va);
    });
    return list;
  }

  /// Parses a YouTube duration badge string (e.g. `"4:15"`, `"25:41"`, `"1:05:20"`)
  /// into total seconds, or returns `0` if empty/unknown, or `-1` if `"LIVE"`.
  static int parseDurationSeconds(String durationText) {
    final clean = durationText.trim().toUpperCase();
    if (clean.isEmpty) return 0;
    if (clean == 'LIVE' || clean.contains('LIVE')) return -1;

    final parts = clean
        .split(':')
        .map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')))
        .toList();
    if (parts.any((p) => p == null)) return 0;

    if (parts.length == 2) {
      return (parts[0]! * 60) + parts[1]!;
    } else if (parts.length == 3) {
      return (parts[0]! * 3600) + (parts[1]! * 60) + parts[2]!;
    }
    return 0;
  }

  /// Returns `true` if [item] has an ideal FYP duration (between 45 seconds and 45 minutes)
  /// so multi-hour nonstop compilations or 24/7 live replays do not clog the Home FYP feed.
  static bool isFypEligibleVideo(YouTubeVideoItem item) {
    if (item.isLive) return false;
    final secs = parseDurationSeconds(item.durationText);
    if (secs < 0) return false; // LIVE stream
    if (secs == 0) return true; // Duration unspecified -> allow
    // Ideal FYP video duration: 45 seconds up to 45 minutes (2700 seconds)
    return secs >= 45 && secs <= 2700;
  }

  /// Fetches related/recommended videos for a specific watched [videoId] via `/youtubei/v1/next`.
  Future<List<YouTubeVideoItem>> fetchRelatedVideosForVideoId(
    String videoId, {
    AppLanguage language = AppLanguage.id,
  }) async {
    final cleanId = videoId.trim();
    if (cleanId.isEmpty) return const [];
    final hl = _hlForLanguage(language);

    try {
      final resp = await _dio.post<dynamic>(
        '$_baseUrl/next?prettyPrint=false',
        data: {
          'context': {
            'client': {
              'clientName': 'WEB',
              'clientVersion': _webClientVersion,
              'hl': hl,
              'gl': language == AppLanguage.id ? 'ID' : 'US',
            },
          },
          'videoId': cleanId,
        },
        options: Options(
          headers: {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
          },
        ),
      );
      final parsed = parseWatchNextResponse(
        _asMap(resp.data),
        videoId: cleanId,
      );
      return parsed.relatedVideos;
    } catch (_) {
      return const [];
    }
  }

  /// Builds the TikTok-FYP-style Home feed:
  /// 1. Fetches high-view popular/viral videos across 5 diverse discovery buckets
  ///    and filters out multi-hour marathon streams via [isFypEligibleVideo].
  /// 2. Ranks FYP candidates by highest view count.
  /// 3. When [watchedVideos] is non-empty, fetches personalized recommendations
  ///    based on the user's recently watched videos (`/next` related videos +
  ///    topic search) and blends them into the Home feed.
  Future<List<YouTubeVideoItem>> fetchFypHomeFeed({
    required List<YouTubeVideoItem> watchedVideos,
    ContentPreference preference = ContentPreference.all,
    AppLanguage language = AppLanguage.id,
  }) async {
    final isId =
        preference == ContentPreference.indonesia ||
        (preference == ContentPreference.all && language == AppLanguage.id);
    final isHi =
        preference == ContentPreference.bollywood ||
        (preference == ContentPreference.all && language == AppLanguage.hi);

    final fypQueries = <String>[
      if (preference == ContentPreference.anime) ...[
        'Anime Opening Ending & Episode Clip Populer HD',
        'Muse Indonesia Ani-One Anime Highlight Terbaik',
        'Anime Fight Scene & Trailer Resmi 4K',
        'OST Anime Populer & Review Anime Terbaru',
      ] else if (preference == ContentPreference.korea) ...[
        'K-Pop Official MV & Korean Variety Show Highlights',
        'K-Drama Best Scenes & OST Official MV',
        'Korean Street Food & Vlog Korea Populer',
        'Korean Entertainment & Idol Stage Performance 4K',
      ] else if (isId) ...[
        'Vlog & Podcast Hiburan Populer Indonesia Terbaru',
        'Official Music Video Lagu Populer Indonesia',
        'Review Gadget Teknologi & Otomotif Indonesia',
        'Trailer Film Sinema & Komedi Stand Up Indonesia',
        'Kisah Nyata Dokumenter & Kuliner Viral Indonesia',
      ] else if (isHi) ...[
        'Popular Indian Creator Vlogs & Comedy Videos',
        'Bollywood Latest Official Music Video Hits',
        'Tech Review & Gadget Unboxing India',
        'Official Movie Trailers & Entertainment India',
        'Documentary & Cricket Highlights India',
      ] else ...[
        'Viral Creator Challenge & Entertainment Videos',
        'Official Music Video Global Hits 4K',
        'Tech Review & Science Documentary Explainer',
        'Official Movie Trailers & Action Clips 4K',
        'Gameplay Highlights & Sports Moments HD',
      ],
    ];

    final watchedIds = watchedVideos.map((v) => v.videoId).toSet();

    final fypFutures = fypQueries.map(
      (q) => searchVideos(q, preference: preference, language: language),
    );

    final personalFutures = <Future<List<YouTubeVideoItem>>>[];
    if (watchedVideos.isNotEmpty) {
      for (final watched in watchedVideos.take(3)) {
        personalFutures.add(
          fetchRelatedVideosForVideoId(watched.videoId, language: language),
        );
      }
      for (final watched in watchedVideos.take(2)) {
        final topicQuery = '${watched.channelName} ${watched.title}'.trim();
        if (topicQuery.isNotEmpty) {
          personalFutures.add(
            searchVideos(
              topicQuery,
              preference: preference,
              language: language,
            ),
          );
        }
      }
    }

    final results = await Future.wait<List<YouTubeVideoItem>>([
      ...personalFutures,
      ...fypFutures,
    ]);

    final personalLists = results.take(personalFutures.length).toList();
    final fypLists = results.skip(personalFutures.length).toList();

    final rawFypPool = <YouTubeVideoItem>[];
    for (final list in fypLists) {
      rawFypPool.addAll(list);
    }

    // Filter out multi-hour marathon/live replay videos so Home feels like a real FYP feed
    final filteredFypPool = rawFypPool.where(isFypEligibleVideo).toList();
    final effectiveFypPool =
        filteredFypPool.length >= 6 ? filteredFypPool : rawFypPool;
    final rankedFyp = sortByHighestViewCount(effectiveFypPool);

    final rawPersonalPool = <YouTubeVideoItem>[];
    for (final list in personalLists) {
      rawPersonalPool.addAll(list);
    }
    final filteredPersonal = rawPersonalPool.where(isFypEligibleVideo).toList();
    final personalPool =
        filteredPersonal.isNotEmpty ? filteredPersonal : rawPersonalPool;

    final seenIds = <String>{...watchedIds};
    final finalFeed = <YouTubeVideoItem>[];

    if (personalPool.isNotEmpty) {
      for (final item in rankedFyp.take(4)) {
        if (seenIds.add(item.videoId)) {
          finalFeed.add(item);
        }
      }
      for (final rec in personalPool) {
        if (seenIds.add(rec.videoId)) {
          finalFeed.add(rec);
        }
      }
      for (final item in rankedFyp) {
        if (seenIds.add(item.videoId)) {
          finalFeed.add(item);
        }
      }
    } else {
      for (final item in rankedFyp) {
        if (seenIds.add(item.videoId)) {
          finalFeed.add(item);
        }
      }
    }

    return finalFeed;
  }

  /// Fetches videos for a category tab on `YouTubeHomeScreen`.
  Future<List<YouTubeVideoItem>> fetchCategoryFeed(
    String categoryKey, {
    ContentPreference preference = ContentPreference.all,
    AppLanguage language = AppLanguage.id,
  }) async {
    final query = buildCategoryQuery(
      categoryKey,
      preference: preference,
      language: language,
    );
    final items = await searchVideos(
      query,
      preference: preference,
      language: language,
      onlyLive: categoryKey == 'live',
    );
    return sortByHighestViewCount(items);
  }

  /// Searches YouTube videos in real time via `/youtubei/v1/search`.
  Future<List<YouTubeVideoItem>> searchVideos(
    String query, {
    ContentPreference preference = ContentPreference.all,
    AppLanguage language = AppLanguage.id,
    bool onlyLive = false,
  }) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return const [];

    final hl = _hlForLanguage(language);
    final gl = _glForPreference(preference, language);

    try {
      final payload = <String, dynamic>{
        'context': {
          'client': {
            'clientName': 'WEB',
            'clientVersion': _webClientVersion,
            'hl': hl,
            'gl': gl,
          },
        },
        'query': cleanQuery,
        if (onlyLive) 'params': 'EgJAAQ%3D%3D',
      };

      final resp = await _dio.post<dynamic>(
        '$_baseUrl/search?prettyPrint=false',
        data: payload,
        options: Options(
          headers: {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
          },
        ),
      );

      final data = _asMap(resp.data);
      return parseSearchResponse(data);
    } catch (e) {
      debugPrint('[YouTubeInnerTubeService] searchVideos error: $e');
      return const [];
    }
  }

  /// Fetches real-time search autocomplete suggestions for the YouTube Search overlay.
  Future<List<String>> fetchSearchSuggestions(
    String query, {
    AppLanguage language = AppLanguage.id,
  }) async {
    final clean = query.trim();
    if (clean.isEmpty) return const [];
    final hl = _hlForLanguage(language);

    try {
      final resp = await _dio.get<dynamic>(
        'https://suggestqueries-clients6.youtube.com/complete/search',
        queryParameters: {
          'client': 'youtube',
          'ds': 'yt',
          'hl': hl,
          'q': clean,
        },
        options: Options(responseType: ResponseType.plain),
      );
      final raw = (resp.data ?? '').toString();
      final startIdx = raw.indexOf('[');
      final endIdx = raw.lastIndexOf(']');
      if (startIdx != -1 && endIdx > startIdx) {
        final jsonList = jsonDecode(raw.substring(startIdx, endIdx + 1));
        if (jsonList is List && jsonList.length >= 2 && jsonList[1] is List) {
          final suggestions = <String>[];
          for (final entry in jsonList[1] as List) {
            if (entry is List && entry.isNotEmpty) {
              final text = entry.first.toString().trim();
              if (text.isNotEmpty) suggestions.add(text);
            }
          }
          return suggestions;
        }
      }
    } catch (_) {}
    return const [];
  }

  /// Fetches the direct playable stream URL, exact matching `User-Agent`, and optional
  /// `contentLength` for fast 5-second dwell inline autoplay on `YouTubeHomeScreen`.
  Future<({String url, String userAgent, int? contentLength})?>
  fetchQuickInlineStreamTarget(String videoId) async {
    try {
      final visitorData = await _fetchVisitorData(videoId);
      final streams = await _fetchPlayerStreams(
        videoId,
        visitorData: visitorData,
      );
      if (streams.muxedUrl != null && streams.muxedUrl!.isNotEmpty) {
        return (
          url: streams.muxedUrl!,
          userAgent: streams.streamUserAgent,
          contentLength: streams.qualityContentLengths['360p'],
        );
      }
      if (streams.hlsUrl != null && streams.hlsUrl!.isNotEmpty) {
        return (
          url: streams.hlsUrl!,
          userAgent: streams.streamUserAgent,
          contentLength: null,
        );
      }
      for (final q in const ['360p', '480p', '720p']) {
        final u = streams.qualityVideoUrls[q];
        if (u != null && u.isNotEmpty) {
          return (
            url: u,
            userAgent: streams.streamUserAgent,
            contentLength: streams.qualityContentLengths[q],
          );
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Fetches ONLY the direct playable stream URLs (`muxedStreamUrl`, `qualityVideoUrls`,
  /// `audioStreamUrl`) for fast 5-second dwell inline autoplay on `YouTubeHomeScreen`.
  Future<String?> fetchQuickInlineStreamUrl(String videoId) async {
    final target = await fetchQuickInlineStreamTarget(videoId);
    return target?.url;
  }

  /// Fetches complete video details, direct ad-free stream URLs (`googlevideo.com`),
  /// related videos (`Up Next`), and real YouTube viewer comments for [videoId].
  Future<YouTubeVideoDetail> fetchVideoDetailAndStreams(
    String videoId, {
    YouTubeVideoItem? initialItem,
    AppLanguage language = AppLanguage.id,
  }) async {
    final hl = _hlForLanguage(language);

    // 1. Fetch /youtubei/v1/next for metadata, visitorData, related videos, and comment token.
    Map<String, dynamic> nextData = const {};
    try {
      final nextResp = await _dio.post<dynamic>(
        '$_baseUrl/next?prettyPrint=false',
        data: {
          'context': {
            'client': {
              'clientName': 'WEB',
              'clientVersion': _webClientVersion,
              'hl': hl,
              'gl': language == AppLanguage.id ? 'ID' : 'US',
            },
          },
          'videoId': videoId,
        },
        options: Options(
          headers: {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
          },
        ),
      );
      nextData = _asMap(nextResp.data);
    } catch (e) {
      debugPrint('[YouTubeInnerTubeService] /next error: $e');
    }

    final parsedNext = parseWatchNextResponse(
      nextData,
      videoId: videoId,
      fallbackItem: initialItem,
    );

    final relatedSearchSeed = [
      if (parsedNext.video.channelName.isNotEmpty)
        parsedNext.video.channelName
      else if (initialItem != null && initialItem.channelName.isNotEmpty)
        initialItem.channelName,
      if (parsedNext.video.title.isNotEmpty)
        parsedNext.video.title
      else if (initialItem != null && initialItem.title.isNotEmpty)
        initialItem.title,
    ].join(' ').trim();

    // 2. In parallel: fetch ad-free streams from /player, viewer comments from /next continuation,
    // and avatar-enriched related videos from /search.
    final results = await Future.wait<dynamic>([
      _fetchPlayerStreams(
        videoId,
        visitorData: parsedNext.visitorData,
        hl: hl,
      ),
      if (parsedNext.commentContinuationToken != null &&
          parsedNext.commentContinuationToken!.isNotEmpty)
        _fetchCommentsContinuation(
          parsedNext.commentContinuationToken!,
          hl: hl,
        )
      else
        Future.value(const <YouTubeComment>[]),
      if (relatedSearchSeed.isNotEmpty)
        searchVideos(relatedSearchSeed, language: language)
      else
        Future.value(const <YouTubeVideoItem>[]),
    ]);

    final streams = results[0] as YouTubeExtractedStreams;
    final comments = results[1] as List<YouTubeComment>;
    final searchedRelated = results[2] as List<YouTubeVideoItem>;

    final resolvedVideo = YouTubeVideoItem(
      videoId: videoId,
      title: parsedNext.video.title.isNotEmpty
          ? parsedNext.video.title
          : (streams.fallbackTitle ?? initialItem?.title ?? 'YouTube Video'),
      thumbnailUrl: parsedNext.video.thumbnailUrl.isNotEmpty
          ? parsedNext.video.thumbnailUrl
          : 'https://i.ytimg.com/vi/$videoId/hq720.jpg',
      channelName: parsedNext.video.channelName.isNotEmpty
          ? parsedNext.video.channelName
          : (streams.fallbackAuthor ?? initialItem?.channelName ?? 'YouTube'),
      channelHandle: parsedNext.video.channelHandle.isNotEmpty
          ? parsedNext.video.channelHandle
          : (initialItem?.channelHandle ?? ''),
      channelId: parsedNext.video.channelId.isNotEmpty
          ? parsedNext.video.channelId
          : (streams.fallbackChannelId ?? initialItem?.channelId ?? ''),
      channelAvatarUrl:
          parsedNext.video.channelAvatarUrl ?? initialItem?.channelAvatarUrl,
      viewCountText: parsedNext.video.viewCountText.isNotEmpty
          ? parsedNext.video.viewCountText
          : (streams.fallbackViewCount ?? initialItem?.viewCountText ?? ''),
      publishedTimeText: parsedNext.video.publishedTimeText.isNotEmpty
          ? parsedNext.video.publishedTimeText
          : (initialItem?.publishedTimeText ?? ''),
      durationText: initialItem?.durationText ?? '',
      isLive: initialItem?.isLive ?? streams.isLiveContent,
    );

    // Enrich related videos with channelAvatarUrl from /search results and resolvedVideo
    final avatarByVideoId = <String, String>{};
    final avatarByChannelName = <String, String>{};
    if (resolvedVideo.channelAvatarUrl != null &&
        resolvedVideo.channelAvatarUrl!.isNotEmpty) {
      avatarByVideoId[resolvedVideo.videoId] = resolvedVideo.channelAvatarUrl!;
      avatarByChannelName[resolvedVideo.channelName.toLowerCase()] =
          resolvedVideo.channelAvatarUrl!;
    }
    for (final item in [...parsedNext.relatedVideos, ...searchedRelated]) {
      final av = item.channelAvatarUrl;
      if (av != null && av.isNotEmpty) {
        avatarByVideoId[item.videoId] = av;
        if (item.channelName.isNotEmpty) {
          avatarByChannelName[item.channelName.toLowerCase()] = av;
        }
      }
    }

    final seenRelIds = <String>{videoId};
    final enrichedRelated = <YouTubeVideoItem>[];

    for (final rawRel in [...parsedNext.relatedVideos, ...searchedRelated]) {
      if (!seenRelIds.add(rawRel.videoId)) continue;
      final enrichedAvatar =
          (rawRel.channelAvatarUrl != null &&
              rawRel.channelAvatarUrl!.isNotEmpty)
          ? rawRel.channelAvatarUrl
          : (avatarByVideoId[rawRel.videoId] ??
                avatarByChannelName[rawRel.channelName.toLowerCase()]);
      enrichedRelated.add(
        YouTubeVideoItem(
          videoId: rawRel.videoId,
          title: rawRel.title,
          thumbnailUrl: rawRel.thumbnailUrl,
          channelName: rawRel.channelName,
          channelHandle: rawRel.channelHandle,
          channelId: rawRel.channelId,
          channelAvatarUrl: enrichedAvatar,
          viewCountText: rawRel.viewCountText,
          publishedTimeText: rawRel.publishedTimeText,
          durationText: rawRel.durationText,
          isLive: rawRel.isLive,
        ),
      );
    }

    // Prioritize related videos that have a channel avatar so vertical mobile list looks complete
    enrichedRelated.sort((a, b) {
      final aHas =
          (a.channelAvatarUrl != null && a.channelAvatarUrl!.isNotEmpty)
          ? 1
          : 0;
      final bHas =
          (b.channelAvatarUrl != null && b.channelAvatarUrl!.isNotEmpty)
          ? 1
          : 0;
      return bHas.compareTo(aHas);
    });

    final effectiveDescription = parsedNext.description.isNotEmpty
        ? parsedNext.description
        : (streams.fallbackDescription ?? '');

    return YouTubeVideoDetail(
      video: resolvedVideo,
      description: effectiveDescription,
      likeCountText: parsedNext.likeCountText,
      subscriberCountText: parsedNext.subscriberCountText,
      muxedStreamUrl: streams.muxedUrl,
      qualityVideoUrls: streams.qualityVideoUrls,
      qualityContentLengths: streams.qualityContentLengths,
      muxedQualities: streams.muxedQualities,
      audioStreamUrl: streams.audioUrl,
      audioContentLength: streams.audioContentLength,
      hlsManifestUrl: streams.hlsUrl,
      streamUserAgent: streams.streamUserAgent,
      streamsFetchedAt: DateTime.now(),
      captionTracks: streams.captionTracks,
      relatedVideos: enrichedRelated,
      comments: comments,
      commentCountText: parsedNext.commentCountText,
    );
  }

  /// Lightweight stream-only refresh used when a signed `googlevideo.com` URL
  /// expires during multi-hour playback or returns HTTP 403 during quality switch.
  Future<YouTubeVideoDetail?> refreshStreamsOnly(
    YouTubeVideoDetail currentDetail, {
    AppLanguage language = AppLanguage.id,
  }) async {
    try {
      final hl = _hlForLanguage(language);
      final visitorData = await _fetchVisitorData(currentDetail.video.videoId);
      final streams = await _fetchPlayerStreams(
        currentDetail.video.videoId,
        visitorData: visitorData,
        hl: hl,
      );
      if (!streams.hasAnyStream) return null;
      return currentDetail.copyWithStreams(
        muxedStreamUrl: streams.muxedUrl,
        qualityVideoUrls: streams.qualityVideoUrls,
        qualityContentLengths: streams.qualityContentLengths,
        muxedQualities: streams.muxedQualities,
        audioStreamUrl: streams.audioUrl,
        audioContentLength: streams.audioContentLength,
        hlsManifestUrl: streams.hlsUrl,
        streamUserAgent: streams.streamUserAgent,
        streamsFetchedAt: DateTime.now(),
      );
    } catch (e) {
      debugPrint('[YouTubeInnerTubeService] refreshStreamsOnly error: $e');
      return null;
    }
  }

  Future<String> _fetchVisitorData(String videoId) async {
    try {
      final resp = await _dio.post<dynamic>(
        '$_baseUrl/next?prettyPrint=false',
        data: {
          'context': {
            'client': {
              'clientName': 'WEB',
              'clientVersion': _webClientVersion,
              'hl': 'id',
              'gl': 'ID',
            },
          },
          'videoId': videoId,
        },
      );
      final map = _asMap(resp.data);
      final rc = _asMap(map['responseContext']);
      final vd = (rc['visitorData'] ?? '').toString().trim();
      if (vd.isNotEmpty) {
        _cachedVisitorData = vd;
      }
      return vd.isNotEmpty ? vd : _cachedVisitorData;
    } catch (_) {
      return _cachedVisitorData;
    }
  }

  Future<YouTubeExtractedStreams> _fetchPlayerStreams(
    String videoId, {
    String visitorData = '',
    String hl = 'id',
  }) async {
    // Ensure a valid visitorData is always present for `VISIONOS` (which otherwise
    // receives LOGIN_REQUIRED on recent videos when visitorData is omitted).
    String effectiveVisitorData = visitorData.trim();
    if (effectiveVisitorData.isNotEmpty) {
      _cachedVisitorData = effectiveVisitorData;
    } else if (_cachedVisitorData.isNotEmpty) {
      effectiveVisitorData = _cachedVisitorData;
    } else {
      effectiveVisitorData = await _fetchVisitorData(videoId);
    }

    // 4-tier InnerTube client chain: VISIONOS (no 10 MB GVS PO-Token wall!) ->
    // ANDROID -> IOS -> ANDROID_VR.
    // Records the exact winning client's User-Agent so video + external audio + HLS
    // always send matching headers to googlevideo.com.
    final clients =
        <
          ({
            Map<String, dynamic> client,
            String userAgent,
            String clientNameId,
            String clientVersion,
          })
        >[
          (
            client: {
              'clientName': 'VISIONOS',
              'clientVersion': _visionOsClientVersion,
              'deviceMake': 'Apple',
              'deviceModel': 'RealityDevice17,1',
              'osName': 'visionOS',
              'osVersion': '26.5.23O471',
              'userAgent': _visionOsUserAgent,
              'hl': hl,
              'gl': 'ID',
              if (effectiveVisitorData.isNotEmpty)
                'visitorData': effectiveVisitorData,
            },
            userAgent: _visionOsUserAgent,
            clientNameId: '101',
            clientVersion: _visionOsClientVersion,
          ),
          (
            client: {
              'clientName': 'ANDROID',
              'clientVersion': _mobileClientVersion,
              'androidSdkVersion': 34,
              'osName': 'Android',
              'osVersion': '14',
              'hl': hl,
              'gl': 'ID',
              if (effectiveVisitorData.isNotEmpty)
                'visitorData': effectiveVisitorData,
            },
            userAgent: YouTubeVideoDetail.defaultAndroidStreamUserAgent,
            clientNameId: '3',
            clientVersion: _mobileClientVersion,
          ),
          (
            client: {
              'clientName': 'IOS',
              'clientVersion': '20.10.4',
              'deviceMake': 'Apple',
              'deviceModel': 'iPhone16,2',
              'osName': 'iPhone',
              'osVersion': '18.2.1.22C161',
              'hl': hl,
              'gl': 'ID',
              if (effectiveVisitorData.isNotEmpty)
                'visitorData': effectiveVisitorData,
            },
            userAgent:
                'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_2_1 like Mac OS X;)',
            clientNameId: '5',
            clientVersion: '20.10.4',
          ),
          (
            client: {
              'clientName': 'ANDROID_VR',
              'clientVersion': '1.60.19',
              'deviceMake': 'Oculus',
              'deviceModel': 'Quest 3',
              'osName': 'Android',
              'osVersion': '12L',
              'androidSdkVersion': 32,
              'hl': hl,
              'gl': 'ID',
              if (effectiveVisitorData.isNotEmpty)
                'visitorData': effectiveVisitorData,
            },
            userAgent:
                'com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
            clientNameId: '28',
            clientVersion: '1.60.19',
          ),
        ];

    for (final cfg in clients) {
      try {
        final resp = await _dio.post<dynamic>(
          '$_baseUrl/player?prettyPrint=false',
          data: {
            'context': {'client': cfg.client},
            'videoId': videoId,
            'contentCheckOk': true,
            'racyCheckOk': true,
          },
          options: Options(
            headers: {
              'User-Agent': cfg.userAgent,
              'X-YouTube-Client-Name': cfg.clientNameId,
              'X-YouTube-Client-Version': cfg.clientVersion,
              if (effectiveVisitorData.isNotEmpty)
                'X-Goog-Visitor-Id': effectiveVisitorData,
            },
          ),
        );

        final data = _asMap(resp.data);
        final status =
            _asMap(data['playabilityStatus'])['status']?.toString() ?? '';
        if (status != 'OK') continue;

        final parsed = parseStreamingData(
          data,
          streamUserAgent: cfg.userAgent,
        );
        if (parsed.hasAnyStream) {
          return parsed;
        }
      } catch (e) {
        debugPrint('[YouTubeInnerTubeService] /player note: $e');
      }
    }

    return const YouTubeExtractedStreams();
  }

  /// Ranks video codec compatibility across Android/Windows hardware decoders:
  /// - `avc1` (H.264): 3 (universal hardware decode for 144p..1080p)
  /// - `vp9` / `vp09`: 2 (broad hardware decode for 1440p & 2160p)
  /// - `av01` (AV1): 1 (fallback only; often black-screens or stalls on older Android GPUs)
  static int _videoCodecCompatibilityRank(String mimeTypeLower) {
    if (mimeTypeLower.contains('avc1') || mimeTypeLower.contains('h264')) {
      return 3;
    }
    if (mimeTypeLower.contains('vp9') || mimeTypeLower.contains('vp09')) {
      return 2;
    }
    if (mimeTypeLower.contains('av01')) {
      return 1;
    }
    return 0;
  }

  /// Ranks adaptive audio stream quality & compatibility:
  /// - `itag 140` (128kbps AAC MP4): 4 (highest stability & quality)
  /// - other `audio/mp4` (`mp4a`): 3
  /// - `itag 251` (160kbps Opus WebM): 2
  /// - other `audio/`: 1
  static int _audioCompatibilityRank(String mimeTypeLower, dynamic itag) {
    if (itag == 140) return 4;
    if (mimeTypeLower.startsWith('audio/mp4')) return 3;
    if (itag == 251) return 2;
    if (mimeTypeLower.startsWith('audio/')) return 1;
    return 0;
  }

  /// Parses `/youtubei/v1/player` `streamingData` into codec-safe, deduplicated
  /// video quality URLs and the best compatible adaptive audio URL.
  static YouTubeExtractedStreams parseStreamingData(
    Map<String, dynamic> playerJson, {
    String streamUserAgent = YouTubeVideoDetail.defaultAndroidStreamUserAgent,
  }) {
    final sd = _asMap(playerJson['streamingData']);
    final vd = _asMap(playerJson['videoDetails']);

    String? muxedUrl;
    String? audioUrl;
    int? audioContentLength;
    int bestAudioRank = -1;
    int bestAudioBitrate = -1;
    final hlsUrl = (sd['hlsManifestUrl'] as String?)?.trim();
    final bestByHeight =
        <int, ({String url, int bitrate, int codecRank, bool isMuxed, int? contentLength})>{};
    final muxedQualities = <String>{};

    int? parseContentLength(dynamic raw) {
      if (raw == null) return null;
      if (raw is int) return raw > 0 ? raw : null;
      final parsed = int.tryParse(raw.toString().trim());
      return (parsed != null && parsed > 0) ? parsed : null;
    }

    final formats = sd['formats'];
    if (formats is List) {
      for (final rawFmt in formats) {
        final fmt = _asMap(rawFmt);
        final url = (fmt['url'] as String?)?.trim();
        if (url == null || url.isEmpty) continue;
        final rawLabel = (fmt['qualityLabel'] ?? '360p').toString();
        final height =
            (fmt['height'] as num?)?.toInt() ??
            YouTubeVideoDetail.extractResolutionHeight(rawLabel);
        final normalizedHeight = height > 0 ? height : 360;
        final bitrate = (fmt['bitrate'] as num?)?.toInt() ?? 0;
        final clen = parseContentLength(fmt['contentLength']);
        final mime = (fmt['mimeType'] ?? '').toString().toLowerCase();
        final codecRank = _videoCodecCompatibilityRank(mime);
        muxedUrl ??= url;
        muxedQualities.add('${normalizedHeight}p');
        final existing = bestByHeight[normalizedHeight];
        if (existing == null ||
            (!existing.isMuxed) ||
            bitrate > existing.bitrate) {
          bestByHeight[normalizedHeight] = (
            url: url,
            bitrate: bitrate,
            codecRank: codecRank,
            isMuxed: true,
            contentLength: clen,
          );
        }
      }
    }

    final adaptive = sd['adaptiveFormats'];
    if (adaptive is List) {
      for (final rawFmt in adaptive) {
        final fmt = _asMap(rawFmt);
        final url = (fmt['url'] as String?)?.trim();
        if (url == null || url.isEmpty) continue;
        final mime = (fmt['mimeType'] ?? '').toString().toLowerCase();
        final itag = fmt['itag'];
        final bitrate = (fmt['bitrate'] as num?)?.toInt() ?? 0;
        final clen = parseContentLength(fmt['contentLength']);

        if (mime.startsWith('video/mp4') || mime.startsWith('video/webm')) {
          final rawLabel = (fmt['qualityLabel'] ?? '').toString().trim();
          final height =
              (fmt['height'] as num?)?.toInt() ??
              YouTubeVideoDetail.extractResolutionHeight(rawLabel);
          if (height > 0) {
            final codecRank = _videoCodecCompatibilityRank(mime);
            final existing = bestByHeight[height];
            // Keep muxed 360p (direct A/V) when already present; otherwise prioritize
            // codec compatibility (`avc1` > `vp9` > `av01`) and then highest bitrate.
            final isBetter =
                existing == null ||
                (!existing.isMuxed &&
                    (codecRank > existing.codecRank ||
                        (codecRank == existing.codecRank &&
                            bitrate > existing.bitrate)));
            if (isBetter) {
              bestByHeight[height] = (
                url: url,
                bitrate: bitrate,
                codecRank: codecRank,
                isMuxed: false,
                contentLength: clen,
              );
            }
          }
        } else if (mime.startsWith('audio/')) {
          final audioRank = _audioCompatibilityRank(mime, itag);
          if (audioRank > bestAudioRank ||
              (audioRank == bestAudioRank && bitrate > bestAudioBitrate)) {
            bestAudioRank = audioRank;
            bestAudioBitrate = bitrate;
            audioUrl = url;
            audioContentLength = clen;
          }
        }
      }
    }

    // Build canonical quality map strictly sorted Highest -> Lowest with zero duplicates
    final sortedHeights = bestByHeight.keys.toList()
      ..sort((a, b) => b.compareTo(a));
    final qualityVideoUrls = <String, String>{
      for (final h in sortedHeights) '${h}p': bestByHeight[h]!.url,
    };
    final qualityContentLengths = <String, int>{
      for (final h in sortedHeights)
        if (bestByHeight[h]!.contentLength != null)
          '${h}p': bestByHeight[h]!.contentLength!,
    };

    return YouTubeExtractedStreams(
      muxedUrl: muxedUrl,
      qualityVideoUrls: qualityVideoUrls,
      qualityContentLengths: qualityContentLengths,
      muxedQualities: muxedQualities,
      audioUrl: audioUrl,
      audioContentLength: audioContentLength,
      hlsUrl: (hlsUrl != null && hlsUrl.isNotEmpty) ? hlsUrl : null,
      streamUserAgent: streamUserAgent,
      isLiveContent: vd['isLiveContent'] == true,
      captionTracks: parseCaptionTracks(playerJson),
      fallbackTitle: vd['title']?.toString(),
      fallbackDescription: vd['shortDescription']?.toString(),
      fallbackAuthor: vd['author']?.toString(),
      fallbackChannelId: vd['channelId']?.toString(),
      fallbackViewCount: vd['viewCount']?.toString(),
    );
  }

  /// Extracts official YouTube caption/subtitle tracks from a `/youtubei/v1/player` response.
  static List<YouTubeCaptionTrack> parseCaptionTracks(
    Map<String, dynamic> playerJson,
  ) {
    final captionsRoot = _asMap(
      _asMap(playerJson['captions'])['playerCaptionsTracklistRenderer'],
    );
    final rawTracks = captionsRoot['captionTracks'];
    if (rawTracks is! List || rawTracks.isEmpty) return const [];

    final tracks = <YouTubeCaptionTrack>[];
    final seenCodes = <String>{};
    YouTubeCaptionTrack? firstTranslatable;

    for (final raw in rawTracks) {
      final map = _asMap(raw);
      final baseUrl = (map['baseUrl'] ?? '').toString().trim();
      if (baseUrl.isEmpty) continue;

      final langCode = (map['languageCode'] ?? 'und').toString().trim();
      final nameText = _extractText(map['name']);
      final kind = (map['kind'] ?? '').toString().trim();
      final isAuto = kind == 'asr';
      final isTranslatable = map['isTranslatable'] == true;

      final track = YouTubeCaptionTrack(
        languageCode: langCode,
        name: nameText.isNotEmpty ? nameText : langCode.toUpperCase(),
        baseUrl: baseUrl,
        isAutoGenerated: isAuto,
        isTranslatable: isTranslatable,
      );
      tracks.add(track);
      seenCodes.add(langCode.toLowerCase());
      if (isTranslatable && firstTranslatable == null) {
        firstTranslatable = track;
      }
    }

    // If a translatable track exists, synthesize convenient auto-translated tracks
    // for Indonesian (id), English (en), and Hindi (hi) if not already native.
    if (firstTranslatable != null) {
      const autoTargets = <({String code, String label})>[
        (code: 'id', label: 'Bahasa Indonesia (Auto)'),
        (code: 'en', label: 'English (Auto)'),
        (code: 'hi', label: 'हिन्दी (Auto)'),
      ];
      for (final target in autoTargets) {
        if (!seenCodes.contains(target.code)) {
          final sep = firstTranslatable.baseUrl.contains('?') ? '&' : '?';
          tracks.add(
            YouTubeCaptionTrack(
              languageCode: target.code,
              name: target.label,
              baseUrl: '${firstTranslatable.baseUrl}${sep}tlang=${target.code}',
              isAutoGenerated: true,
              isTranslatable: false,
            ),
          );
        }
      }
    }

    return tracks;
  }

  /// Fetches and parses timed subtitle cues from a YouTube caption track `baseUrl`.
  Future<List<YouTubeSubtitleCue>> fetchSubtitleCues(
    String trackBaseUrl,
  ) async {
    final cleanUrl = trackBaseUrl.trim();
    if (cleanUrl.isEmpty) return const [];

    try {
      final sep = cleanUrl.contains('?') ? '&' : '?';
      final json3Url = cleanUrl.contains('fmt=')
          ? cleanUrl
          : '$cleanUrl${sep}fmt=json3';
      final resp = await _dio.get<dynamic>(
        json3Url,
        options: Options(responseType: ResponseType.plain),
      );
      final raw = (resp.data ?? '').toString();
      final parsed = parseTimedTextResponse(raw);
      if (parsed.isNotEmpty) return parsed;
    } catch (_) {}

    try {
      final resp = await _dio.get<dynamic>(
        cleanUrl,
        options: Options(responseType: ResponseType.plain),
      );
      return parseTimedTextResponse((resp.data ?? '').toString());
    } catch (_) {
      return const [];
    }
  }

  /// Parses YouTube `timedtext` responses in either `json3` (`{"events": [...]}`)
  /// or XML (`<text start="1.2" dur="3.4">...</text>`) format.
  static List<YouTubeSubtitleCue> parseTimedTextResponse(String rawBody) {
    final trimmed = rawBody.trim();
    if (trimmed.isEmpty) return const [];

    final cues = <YouTubeSubtitleCue>[];

    // 1. Try JSON3 format
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        final events = _asMap(decoded)['events'];
        if (events is List) {
          for (final ev in events) {
            final evMap = _asMap(ev);
            final startMs = (evMap['tStartMs'] as num?)?.toInt() ?? 0;
            final durMs = (evMap['dDurationMs'] as num?)?.toInt() ?? 2500;
            final segs = evMap['segs'];
            if (segs is List && segs.isNotEmpty) {
              final text = segs
                  .map((s) => (_asMap(s)['utf8'] ?? '').toString())
                  .join()
                  .replaceAll('\n', ' ')
                  .trim();
              if (text.isNotEmpty) {
                cues.add(
                  YouTubeSubtitleCue(
                    start: Duration(milliseconds: startMs),
                    end: Duration(milliseconds: startMs + durMs),
                    text: _unescapeHtml(text),
                  ),
                );
              }
            }
          }
        }
        if (cues.isNotEmpty) return cues;
      } catch (_) {}
    }

    // 2. Fallback: XML <text start="12.34" dur="2.5">...</text>
    final textRegex = RegExp(
      r'<text[^>]*start="([\d.]+)"[^>]*dur="([\d.]+)"[^>]*>([\s\S]*?)<\/text>',
      caseSensitive: false,
    );
    for (final match in textRegex.allMatches(trimmed)) {
      final startSec = double.tryParse(match.group(1) ?? '0') ?? 0.0;
      final durSec = double.tryParse(match.group(2) ?? '2.5') ?? 2.5;
      final rawText = (match.group(3) ?? '')
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .replaceAll('\n', ' ')
          .trim();
      final text = _unescapeHtml(rawText);
      if (text.isNotEmpty) {
        final startMs = (startSec * 1000).round();
        final durMs = (durSec * 1000).round();
        cues.add(
          YouTubeSubtitleCue(
            start: Duration(milliseconds: startMs),
            end: Duration(milliseconds: startMs + durMs),
            text: text,
          ),
        );
      }
    }

    return cues;
  }

  static String _unescapeHtml(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }

  Future<List<YouTubeComment>> _fetchCommentsContinuation(
    String token, {
    String hl = 'id',
  }) async {
    try {
      final resp = await _dio.post<dynamic>(
        '$_baseUrl/next?prettyPrint=false',
        data: {
          'context': {
            'client': {
              'clientName': 'WEB',
              'clientVersion': _webClientVersion,
              'hl': hl,
              'gl': 'ID',
            },
          },
          'continuation': token,
        },
        options: Options(
          headers: {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
          },
        ),
      );
      final data = _asMap(resp.data);
      return parseCommentsResponse(data);
    } catch (e) {
      debugPrint('[YouTubeInnerTubeService] comments error: $e');
      return const [];
    }
  }

  /// Parses `/youtubei/v1/search` JSON into a list of [YouTubeVideoItem]s,
  /// supporting `videoRenderer`, `lockupViewModel`, `compactVideoRenderer`,
  /// `gridVideoRenderer`, and `videoWithContextRenderer`.
  static List<YouTubeVideoItem> parseSearchResponse(
    Map<String, dynamic> searchJson,
  ) {
    final videos = <YouTubeVideoItem>[];
    final seenIds = <String>{};

    void scanNode(dynamic node) {
      if (node is Map) {
        for (final key in const [
          'videoRenderer',
          'compactVideoRenderer',
          'gridVideoRenderer',
          'videoWithContextRenderer',
        ]) {
          if (node.containsKey(key)) {
            final vr = _asMap(node[key]);
            final parsed = _parseVideoRenderer(vr);
            if (parsed != null && seenIds.add(parsed.videoId)) {
              videos.add(parsed);
            }
            return;
          }
        }
        if (node.containsKey('lockupViewModel')) {
          final lvm = _asMap(node['lockupViewModel']);
          final parsed = _parseLockupViewModel(lvm);
          if (parsed != null && seenIds.add(parsed.videoId)) {
            videos.add(parsed);
          }
          return;
        }
        for (final val in node.values) {
          scanNode(val);
        }
      } else if (node is List) {
        for (final item in node) {
          scanNode(item);
        }
      }
    }

    scanNode(searchJson['contents'] ?? searchJson);
    return videos;
  }

  static YouTubeVideoItem? _parseVideoRenderer(Map<String, dynamic> vr) {
    final videoId = (vr['videoId'] ?? '').toString().trim();
    if (videoId.isEmpty) return null;

    final title = _extractText(vr['title']);
    if (title.isEmpty) return null;

    final thumbUrl =
        _extractLastThumbnailUrl(vr['thumbnail']) ??
        'https://i.ytimg.com/vi/$videoId/hq720.jpg';

    final ownerRuns = _asMap(vr['ownerText'])['runs'];
    final longBylineRuns = _asMap(vr['longBylineText'])['runs'];
    final shortBylineRuns = _asMap(vr['shortBylineText'])['runs'];
    final channelName = _extractText(vr['ownerText']).isNotEmpty
        ? _extractText(vr['ownerText'])
        : (_extractText(vr['longBylineText']).isNotEmpty
              ? _extractText(vr['longBylineText'])
              : _extractText(vr['shortBylineText']));

    String channelHandle = '';
    String channelId = '';
    final runs = (ownerRuns is List && ownerRuns.isNotEmpty)
        ? ownerRuns
        : ((longBylineRuns is List && longBylineRuns.isNotEmpty)
              ? longBylineRuns
              : (shortBylineRuns is List ? shortBylineRuns : const []));
    if (runs.isNotEmpty) {
      final firstRun = _asMap(runs.first);
      final browseEp = _asMap(
        _asMap(firstRun['navigationEndpoint'])['browseEndpoint'],
      );
      channelId = (browseEp['browseId'] ?? '').toString();
      final canonical = (browseEp['canonicalBaseUrl'] ?? '').toString().trim();
      if (canonical.startsWith('/@')) {
        channelHandle = canonical.substring(1);
      } else if (canonical.startsWith('/c/') || canonical.startsWith('/user/')) {
        final slug = canonical.split('/').where((p) => p.isNotEmpty).last;
        if (slug.isNotEmpty && !YouTubeVideoItem.isRawChannelId(slug)) {
          channelHandle = '@$slug';
        }
      }
    }

    final channelAvatarUrl =
        _extractLastThumbnailUrl(
          _asMap(
            _asMap(
              vr['channelThumbnailSupportedRenderers'],
            )['channelThumbnailWithLinkRenderer'],
          )['thumbnail'],
        ) ??
        _extractLastThumbnailUrl(vr['channelThumbnail']) ??
        _extractAvatarFromNode(vr['channelThumbnailSupportedRenderers']) ??
        _extractAvatarFromNode(vr['owner']);

    final durationText = _extractText(vr['lengthText']);
    final isLive =
        durationText.isEmpty &&
        (vr['badges']?.toString().contains('LIVE') == true ||
            vr['thumbnailOverlays']?.toString().contains('LIVE') == true);

    final viewCountText = _extractText(vr['shortViewCountText']).isNotEmpty
        ? _extractText(vr['shortViewCountText'])
        : _extractText(vr['viewCountText']);
    final publishedTimeText = _extractText(vr['publishedTimeText']);

    return YouTubeVideoItem(
      videoId: videoId,
      title: title,
      thumbnailUrl: thumbUrl,
      channelName: channelName.isNotEmpty ? channelName : 'YouTube',
      channelHandle: channelHandle,
      channelId: channelId,
      channelAvatarUrl: channelAvatarUrl,
      viewCountText: viewCountText,
      publishedTimeText: publishedTimeText,
      durationText: isLive ? 'LIVE' : durationText,
      isLive: isLive,
    );
  }

  /// Parses `/youtubei/v1/next` response for primary metadata, related videos,
  /// and comment continuation token.
  static ({
    YouTubeVideoItem video,
    String description,
    String likeCountText,
    String subscriberCountText,
    String commentCountText,
    String? commentContinuationToken,
    String visitorData,
    List<YouTubeVideoItem> relatedVideos,
  }) parseWatchNextResponse(
    Map<String, dynamic> nextJson, {
    required String videoId,
    YouTubeVideoItem? fallbackItem,
  }) {
    final visitorData =
        (_asMap(nextJson['responseContext'])['visitorData'] ?? '').toString();

    final twoCol = _asMap(
      _asMap(nextJson['contents'])['twoColumnWatchNextResults'],
    );
    final primContents =
        _asMap(_asMap(twoCol['results'])['results'])['contents'];

    String title = fallbackItem?.title ?? '';
    String viewCountText = fallbackItem?.viewCountText ?? '';
    String publishedTimeText = fallbackItem?.publishedTimeText ?? '';
    String likeCountText = '';
    String description = '';
    String channelName = fallbackItem?.channelName ?? '';
    String channelHandle = fallbackItem?.channelHandle ?? '';
    String channelId = fallbackItem?.channelId ?? '';
    String? channelAvatarUrl = fallbackItem?.channelAvatarUrl;
    String subscriberCountText = '';
    String commentCountText = '';
    String? commentToken;

    if (primContents is List) {
      for (final rawItem in primContents) {
        final item = _asMap(rawItem);
        if (item.containsKey('videoPrimaryInfoRenderer')) {
          final vpi = _asMap(item['videoPrimaryInfoRenderer']);
          final t = _extractText(vpi['title']);
          if (t.isNotEmpty) title = t;

          final vc = _extractText(
            _asMap(
              _asMap(vpi['viewCount'])['videoViewCountRenderer'],
            )['shortViewCount'],
          );
          final vcFull = _extractText(
            _asMap(
              _asMap(vpi['viewCount'])['videoViewCountRenderer'],
            )['viewCount'],
          );
          if (vc.isNotEmpty) {
            viewCountText = vc;
          } else if (vcFull.isNotEmpty) {
            viewCountText = vcFull;
          }

          final dt = _extractText(vpi['relativeDateText']).isNotEmpty
              ? _extractText(vpi['relativeDateText'])
              : _extractText(vpi['dateText']);
          if (dt.isNotEmpty) publishedTimeText = dt;
        } else if (item.containsKey('videoSecondaryInfoRenderer')) {
          final vsi = _asMap(item['videoSecondaryInfoRenderer']);
          final desc = _extractText(vsi['attributedDescription']).isNotEmpty
              ? _extractText(vsi['attributedDescription'])
              : _extractText(vsi['description']);
          if (desc.isNotEmpty) description = desc;

          final owner = _asMap(
            _asMap(vsi['owner'])['videoOwnerRenderer'],
          );
          final cName = _extractText(owner['title']);
          if (cName.isNotEmpty) channelName = cName;

          subscriberCountText = _extractText(owner['subscriberCountText']);
          channelAvatarUrl ??= _extractLastThumbnailUrl(owner['thumbnail']);

          final browseEp = _asMap(
            _asMap(owner['navigationEndpoint'])['browseEndpoint'],
          );
          if (channelId.isEmpty) {
            channelId = (browseEp['browseId'] ?? '').toString();
          }
          final canonical = (browseEp['canonicalBaseUrl'] ?? '').toString();
          if (canonical.startsWith('/@')) {
            channelHandle = canonical.substring(1);
          }
        } else if (item.containsKey('itemSectionRenderer')) {
          final isr = _asMap(item['itemSectionRenderer']);
          final contents = isr['contents'];
          if (contents is List) {
            for (final c in contents) {
              final cm = _asMap(c);
              if (cm.containsKey('commentsEntryPointHeaderRenderer')) {
                final cep = _asMap(cm['commentsEntryPointHeaderRenderer']);
                commentCountText = _extractText(cep['commentCount']);
              } else if (cm.containsKey('continuationItemRenderer')) {
                final cir = _asMap(cm['continuationItemRenderer']);
                final tok = _asMap(
                  _asMap(cir['continuationEndpoint'])['continuationCommand'],
                )['token']?.toString();
                if (tok != null && tok.isNotEmpty) {
                  commentToken ??= tok;
                }
              }
            }
          }
        }
      }
    }

    // Parse related videos from secondaryResults
    final relatedVideos = <YouTubeVideoItem>[];
    final seenIds = <String>{videoId};

    void scanRelated(dynamic node) {
      if (node is Map) {
        if (node.containsKey('compactVideoRenderer')) {
          final cvr = _asMap(node['compactVideoRenderer']);
          final parsed = _parseVideoRenderer(cvr);
          if (parsed != null && seenIds.add(parsed.videoId)) {
            relatedVideos.add(parsed);
          }
          return;
        }
        if (node.containsKey('lockupViewModel')) {
          final lvm = _asMap(node['lockupViewModel']);
          final parsed = _parseLockupViewModel(lvm);
          if (parsed != null && seenIds.add(parsed.videoId)) {
            relatedVideos.add(parsed);
          }
          return;
        }
        for (final val in node.values) {
          scanRelated(val);
        }
      } else if (node is List) {
        for (final el in node) {
          scanRelated(el);
        }
      }
    }

    scanRelated(twoCol['secondaryResults']);

    return (
      video: YouTubeVideoItem(
        videoId: videoId,
        title: title,
        thumbnailUrl:
            fallbackItem?.thumbnailUrl ??
            'https://i.ytimg.com/vi/$videoId/hq720.jpg',
        channelName: channelName,
        channelHandle: channelHandle,
        channelId: channelId,
        channelAvatarUrl: channelAvatarUrl,
        viewCountText: viewCountText,
        publishedTimeText: publishedTimeText,
        durationText: fallbackItem?.durationText ?? '',
        isLive: fallbackItem?.isLive ?? false,
      ),
      description: description,
      likeCountText: likeCountText,
      subscriberCountText: subscriberCountText,
      commentCountText: commentCountText,
      commentContinuationToken: commentToken,
      visitorData: visitorData,
      relatedVideos: relatedVideos,
    );
  }

  static YouTubeVideoItem? _parseLockupViewModel(Map<String, dynamic> lvm) {
    final contentId = (lvm['contentId'] ?? '').toString().trim();
    if (contentId.isEmpty || contentId.length != 11) return null;

    final meta = _asMap(
      _asMap(lvm['metadata'])['lockupMetadataViewModel'],
    );
    final title = (_asMap(meta['title'])['content'] ?? '').toString().trim();
    if (title.isEmpty) return null;

    final rows = _asMap(
      _asMap(meta['metadata'])['contentMetadataViewModel'],
    )['metadataRows'];

    String channelName = 'YouTube';
    String viewCountText = '';
    String publishedTimeText = '';

    if (rows is List && rows.isNotEmpty) {
      final firstParts = _asMap(rows.first)['metadataParts'];
      if (firstParts is List && firstParts.isNotEmpty) {
        channelName =
            (_asMap(_asMap(firstParts.first)['text'])['content'] ?? 'YouTube')
                .toString();
      }
      if (rows.length >= 2) {
        final secondParts = _asMap(rows[1])['metadataParts'];
        if (secondParts is List) {
          if (secondParts.isNotEmpty) {
            viewCountText =
                (_asMap(_asMap(secondParts[0])['text'])['content'] ?? '')
                    .toString();
          }
          if (secondParts.length >= 2) {
            publishedTimeText =
                (_asMap(_asMap(secondParts[1])['text'])['content'] ?? '')
                    .toString();
          }
        }
      }
    }

    String durationText = '';
    final contentImage = _asMap(lvm['contentImage']);
    final thumbVm = _asMap(contentImage['thumbnailViewModel']);
    final overlays = thumbVm['overlays'];
    if (overlays is List) {
      for (final ov in overlays) {
        final badges = _asMap(
          _asMap(ov)['thumbnailOverlayBadgeViewModel'],
        )['thumbnailBadges'];
        if (badges is List && badges.isNotEmpty) {
          final bvm = _asMap(_asMap(badges.first)['thumbnailBadgeViewModel']);
          final t = (bvm['text'] ?? '').toString().trim();
          if (t.isNotEmpty) {
            durationText = t;
            break;
          }
        }
      }
    }

    final channelAvatarUrl =
        _extractAvatarFromNode(meta['image']) ??
        _extractAvatarFromNode(lvm['metadata']);

    return YouTubeVideoItem(
      videoId: contentId,
      title: title,
      thumbnailUrl: 'https://i.ytimg.com/vi/$contentId/hq720.jpg',
      channelName: channelName,
      channelHandle: '',
      channelAvatarUrl: channelAvatarUrl,
      viewCountText: viewCountText,
      publishedTimeText: publishedTimeText,
      durationText: durationText,
    );
  }

  /// Recursively locates an avatar thumbnail URL from YouTube's `decoratedAvatarViewModel`,
  /// `avatarViewModel`, `sources`, or `thumbnails` trees.
  static String? _extractAvatarFromNode(dynamic node) {
    if (node == null) return null;
    if (node is Map) {
      for (final listKey in const ['sources', 'thumbnails']) {
        final list = node[listKey];
        if (list is List && list.isNotEmpty) {
          final last = _asMap(list.last);
          final url = (last['url'] ?? '').toString().trim();
          if (url.isNotEmpty) {
            return url.startsWith('//') ? 'https:$url' : url;
          }
        }
      }
      for (final val in node.values) {
        final found = _extractAvatarFromNode(val);
        if (found != null && found.isNotEmpty) return found;
      }
    } else if (node is List) {
      for (final item in node) {
        final found = _extractAvatarFromNode(item);
        if (found != null && found.isNotEmpty) return found;
      }
    }
    return null;
  }

  /// Parses YouTube comments from a `/youtubei/v1/next` continuation response.
  static List<YouTubeComment> parseCommentsResponse(
    Map<String, dynamic> commJson,
  ) {
    final comments = <YouTubeComment>[];
    final seenIds = <String>{};

    void scanComments(dynamic node) {
      if (node is Map) {
        if (node.containsKey('commentEntityPayload')) {
          final cep = _asMap(node['commentEntityPayload']);
          final props = _asMap(cep['properties']);
          final author = _asMap(cep['author']);
          final toolbar = _asMap(cep['toolbar']);

          final cid = (props['commentId'] ?? '').toString();
          final content = (_asMap(props['content'])['content'] ?? '')
              .toString()
              .trim();
          if (content.isNotEmpty && seenIds.add(cid.isEmpty ? content : cid)) {
            comments.add(
              YouTubeComment(
                commentId: cid.isEmpty ? '${comments.length}' : cid,
                authorName:
                    (author['displayName'] ?? '@user').toString().trim(),
                authorAvatarUrl: (author['avatarThumbnailUrl'] as String?)
                    ?.trim(),
                publishedTimeText: (props['publishedTime'] ?? '').toString(),
                content: content,
                likeCountText:
                    (toolbar['likeCountNotliked'] ?? toolbar['likeCountA11y'] ?? '')
                        .toString()
                        .trim(),
              ),
            );
          }
          return;
        }
        if (node.containsKey('commentRenderer')) {
          final cr = _asMap(node['commentRenderer']);
          final cid = (cr['commentId'] ?? '').toString();
          final content = _extractText(cr['contentText']);
          if (content.isNotEmpty && seenIds.add(cid.isEmpty ? content : cid)) {
            comments.add(
              YouTubeComment(
                commentId: cid.isEmpty ? '${comments.length}' : cid,
                authorName: _extractText(cr['authorText']).isNotEmpty
                    ? _extractText(cr['authorText'])
                    : '@user',
                authorAvatarUrl: _extractLastThumbnailUrl(
                  cr['authorThumbnail'],
                ),
                publishedTimeText: _extractText(cr['publishedTimeText']),
                content: content,
                likeCountText: _extractText(cr['voteCount']),
              ),
            );
          }
          return;
        }
        for (final val in node.values) {
          scanComments(val);
        }
      } else if (node is List) {
        for (final item in node) {
          scanComments(item);
        }
      }
    }

    scanComments(commJson);
    return comments;
  }

  static Map<String, dynamic> _asMap(dynamic val) {
    if (val is Map<String, dynamic>) return val;
    if (val is Map) return Map<String, dynamic>.from(val);
    return const {};
  }

  static String _extractText(dynamic node) {
    if (node == null) return '';
    if (node is String) return node.trim();
    if (node is Map) {
      if (node['simpleText'] != null) {
        return node['simpleText'].toString().trim();
      }
      if (node['content'] != null) {
        return node['content'].toString().trim();
      }
      final runs = node['runs'];
      if (runs is List) {
        return runs
            .map((r) => (r is Map ? (r['text'] ?? '') : '').toString())
            .join()
            .trim();
      }
    }
    return '';
  }

  static String? _extractLastThumbnailUrl(dynamic thumbNode) {
    final map = _asMap(thumbNode);
    final list = map['thumbnails'];
    if (list is List && list.isNotEmpty) {
      final last = _asMap(list.last);
      final url = (last['url'] ?? '').toString().trim();
      if (url.isNotEmpty) {
        return url.startsWith('//') ? 'https:$url' : url;
      }
    }
    return null;
  }
}

class YouTubeExtractedStreams {
  final String? muxedUrl;
  final Map<String, String> qualityVideoUrls;
  final Map<String, int> qualityContentLengths;
  final Set<String> muxedQualities;
  final String? audioUrl;
  final int? audioContentLength;
  final String? hlsUrl;
  final String streamUserAgent;
  final bool isLiveContent;
  final List<YouTubeCaptionTrack> captionTracks;
  final String? fallbackTitle;
  final String? fallbackDescription;
  final String? fallbackAuthor;
  final String? fallbackChannelId;
  final String? fallbackViewCount;

  const YouTubeExtractedStreams({
    this.muxedUrl,
    this.qualityVideoUrls = const {},
    this.qualityContentLengths = const {},
    this.muxedQualities = const {},
    this.audioUrl,
    this.audioContentLength,
    this.hlsUrl,
    this.streamUserAgent = YouTubeVideoDetail.defaultAndroidStreamUserAgent,
    this.isLiveContent = false,
    this.captionTracks = const [],
    this.fallbackTitle,
    this.fallbackDescription,
    this.fallbackAuthor,
    this.fallbackChannelId,
    this.fallbackViewCount,
  });

  bool get hasAnyStream =>
      (muxedUrl != null && muxedUrl!.isNotEmpty) ||
      qualityVideoUrls.isNotEmpty ||
      (hlsUrl != null && hlsUrl!.isNotEmpty);
}
