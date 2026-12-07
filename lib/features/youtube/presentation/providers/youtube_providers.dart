import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../home/presentation/providers/home_providers.dart';
import '../../data/services/youtube_innertube_service.dart';
import '../../data/services/youtube_media_notification_service.dart';
import '../../domain/entities/youtube_models.dart';

/// Singleton service provider for YouTube InnerTube API requests.
final youtubeInnerTubeServiceProvider = Provider<YouTubeInnerTubeService>((
  ref,
) {
  return YouTubeInnerTubeService();
});

/// Active category chip on `YouTubeHomeScreen` (`home`, `music`, `subs`, `live`, `movies`, `gaming`, `sports`).
final youtubeActiveCategoryProvider = StateProvider<String>((ref) => 'home');

/// Current submitted search query on `YouTubeHomeScreen`.
final youtubeSubmittedQueryProvider = StateProvider<String>((ref) => '');

/// Whether the full-screen YouTube search overlay (`youtube_search.jpg`) is open.
final youtubeSearchOverlayOpenProvider = StateProvider<bool>((ref) => false);

/// Live search input text inside the YouTube search overlay for autocomplete suggestions.
final youtubeSearchDraftProvider = StateProvider<String>((ref) => '');

/// Fetches real-time autocomplete suggestions while typing in the YouTube search overlay.
final youtubeSearchSuggestionsProvider =
    FutureProvider.autoDispose<List<String>>((ref) async {
      final draft = ref.watch(youtubeSearchDraftProvider).trim();
      if (draft.isEmpty) return const [];
      final lang = ref.watch(appLanguageProvider);
      final service = ref.watch(youtubeInnerTubeServiceProvider);
      return service.fetchSearchSuggestions(draft, language: lang);
    });

/// Fetches the main video feed for `YouTubeHomeScreen` based on either:
/// - Active search query ([youtubeSubmittedQueryProvider]),
/// - Subscribed channels ([youtubeSubscriptionsProvider]) when tab is `'subs'`,
/// - FYP High-View Popular + Watched-Video Personalized feed when tab is `'home'`, or
/// - Category discovery feed ([youtubeActiveCategoryProvider]).
final youtubeHomeFeedProvider =
    FutureProvider.autoDispose<List<YouTubeVideoItem>>((ref) async {
      final service = ref.watch(youtubeInnerTubeServiceProvider);
      final lang = ref.watch(appLanguageProvider);
      final pref = ref.watch(contentPreferenceProvider);
      final query = ref.watch(youtubeSubmittedQueryProvider).trim();
      final category = ref.watch(youtubeActiveCategoryProvider);

      if (query.isNotEmpty) {
        return service.searchVideos(query, preference: pref, language: lang);
      }

      if (category == 'subs') {
        final subs = ref.watch(youtubeSubscriptionsProvider);
        if (subs.isEmpty) return const [];
        final subQueries = subs
            .take(4)
            .map((c) => c.channelName)
            .where((n) => n.isNotEmpty)
            .join(' | ');
        return service.searchVideos(
          subQueries,
          preference: pref,
          language: lang,
        );
      }

      if (category == 'home') {
        final watchedVideos = ref.watch(youtubeWatchHistoryProvider);
        return service.fetchFypHomeFeed(
          watchedVideos: watchedVideos,
          preference: pref,
          language: lang,
        );
      }

      return service.fetchCategoryFeed(
        category,
        preference: pref,
        language: lang,
      );
    });

/// Resolves complete ad-free stream URLs, description, related videos, and comments for a video.
final youtubeVideoDetailProvider = FutureProvider.autoDispose
    .family<YouTubeVideoDetail, YouTubeVideoItem>((ref, item) async {
      final service = ref.watch(youtubeInnerTubeServiceProvider);
      final lang = ref.watch(appLanguageProvider);
      return service.fetchVideoDetailAndStreams(
        item.videoId,
        initialItem: item,
        language: lang,
      );
    });

/// Persists watched YouTube videos in Hive so the Home feed dynamically recommends
/// related videos based on what the user has watched.
class YouTubeWatchHistoryNotifier
    extends StateNotifier<List<YouTubeVideoItem>> {
  static const String _hiveKey = 'youtube_watch_history_v1';

  YouTubeWatchHistoryNotifier() : super(const []) {
    _load();
  }

  void _load() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      final box = Hive.box(AppConstants.settingsBox);
      final raw = box.get(_hiveKey);
      if (raw is List) {
        state = raw
            .whereType<Map>()
            .map((m) => YouTubeVideoItem.fromJson(Map<String, dynamic>.from(m)))
            .where((v) => v.videoId.isNotEmpty)
            .toList();
      }
    } catch (_) {}
  }

  void _save() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      final box = Hive.box(AppConstants.settingsBox);
      box.put(_hiveKey, state.map((v) => v.toJson()).toList());
    } catch (_) {}
  }

  void recordWatchedVideo(YouTubeVideoItem video) {
    if (video.videoId.trim().isEmpty) return;
    final filtered = state
        .where((v) => v.videoId != video.videoId)
        .take(14)
        .toList();
    state = [video, ...filtered];
    _save();
  }
}

final youtubeWatchHistoryProvider =
    StateNotifierProvider<YouTubeWatchHistoryNotifier, List<YouTubeVideoItem>>((
      ref,
    ) {
      return YouTubeWatchHistoryNotifier();
    });

/// Persists YouTube search history entries in Hive.
///
/// Starts completely empty (`const []`) for new users. When a user searches a query,
/// it is stored without a thumbnail (`thumbnailUrl: null`). Only when the user
/// actually watches a video that is relevant to a search query does that history
/// entry receive the watched video's 16:9 thumbnail (`recordWatchedVideo`).
class YouTubeSearchHistoryNotifier
    extends StateNotifier<List<YouTubeSearchHistoryEntry>> {
  static const String _hiveKey = 'youtube_search_history_v2';

  YouTubeSearchHistoryNotifier() : super(const []) {
    _load();
  }

  void _load() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      final box = Hive.box(AppConstants.settingsBox);
      final raw = box.get(_hiveKey);
      if (raw is List) {
        state = raw
            .whereType<Map>()
            .map(YouTubeSearchHistoryEntry.fromJson)
            .where((e) => e.query.trim().isNotEmpty)
            .toList();
      }
    } catch (_) {}
  }

  void _save() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      final box = Hive.box(AppConstants.settingsBox);
      box.put(_hiveKey, state.map((e) => e.toJson()).toList());
    } catch (_) {}
  }

  void addQuery(String query, {String? thumbnailUrl}) {
    final clean = query.trim();
    if (clean.isEmpty) return;
    final existing = state.firstWhere(
      (e) => e.query.toLowerCase() == clean.toLowerCase(),
      orElse: () => YouTubeSearchHistoryEntry(query: clean),
    );
    final nextEntry = YouTubeSearchHistoryEntry(
      query: clean,
      thumbnailUrl: thumbnailUrl ?? existing.thumbnailUrl,
    );
    final filtered = state
        .where((e) => e.query.toLowerCase() != clean.toLowerCase())
        .take(19)
        .toList();
    state = [nextEntry, ...filtered];
    _save();
  }

  /// Checks whether [query] is relevant to [video] (matching keywords in title,
  /// channelName, or channelHandle).
  static bool isQueryRelevantToVideo(String query, YouTubeVideoItem video) {
    final qClean = query.trim().toLowerCase();
    if (qClean.isEmpty) return false;

    final haystack =
        '${video.title} ${video.channelName} ${video.channelHandle}'
            .toLowerCase();
    if (haystack.contains(qClean)) return true;

    final tokens = qClean
        .split(RegExp(r'\s+'))
        .where((t) => t.length >= 2)
        .toList();
    if (tokens.isEmpty) return false;

    final matchedCount = tokens.where((t) => haystack.contains(t)).length;
    return matchedCount >= (tokens.length / 2).ceil();
  }

  /// Associates [video.highResThumbnailUrl] with any search history entry that either
  /// matches [activeSearchQuery] or is relevant to the watched [video].
  void recordWatchedVideo(YouTubeVideoItem video, {String? activeSearchQuery}) {
    final thumb = video.highResThumbnailUrl;
    if (thumb.isEmpty || state.isEmpty) return;

    final activeLower = (activeSearchQuery ?? '').trim().toLowerCase();
    var changed = false;

    final updated = state.map((entry) {
      final entryLower = entry.query.trim().toLowerCase();
      final isActiveMatch = activeLower.isNotEmpty && entryLower == activeLower;
      final isRelevant = isQueryRelevantToVideo(entry.query, video);

      if (isActiveMatch || isRelevant) {
        if (entry.thumbnailUrl != thumb) {
          changed = true;
          return YouTubeSearchHistoryEntry(
            query: entry.query,
            thumbnailUrl: thumb,
          );
        }
      }
      return entry;
    }).toList();

    if (changed) {
      state = updated;
      _save();
    }
  }

  void removeQuery(String query) {
    final clean = query.trim().toLowerCase();
    state = state.where((e) => e.query.toLowerCase() != clean).toList();
    _save();
  }
}

final youtubeSearchHistoryProvider =
    StateNotifierProvider<
      YouTubeSearchHistoryNotifier,
      List<YouTubeSearchHistoryEntry>
    >((ref) {
      return YouTubeSearchHistoryNotifier();
    });

/// Persists locally subscribed YouTube channels inside Cineva.
class YouTubeSubscriptionsNotifier
    extends StateNotifier<List<YouTubeSubscribedChannel>> {
  static const String _hiveKey = 'youtube_subscriptions_v1';

  YouTubeSubscriptionsNotifier() : super(const []) {
    _load();
  }

  void _load() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      final box = Hive.box(AppConstants.settingsBox);
      final raw = box.get(_hiveKey);
      if (raw is List) {
        state = raw
            .whereType<Map>()
            .map(YouTubeSubscribedChannel.fromJson)
            .toList();
      }
    } catch (_) {}
  }

  void _save() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      final box = Hive.box(AppConstants.settingsBox);
      box.put(_hiveKey, state.map((e) => e.toJson()).toList());
    } catch (_) {}
  }

  bool isSubscribed(String channelNameOrId) {
    final clean = channelNameOrId.trim().toLowerCase();
    if (clean.isEmpty) return false;
    return state.any(
      (c) =>
          c.channelId.toLowerCase() == clean ||
          c.channelName.toLowerCase() == clean,
    );
  }

  void toggleSubscription(YouTubeVideoItem video) {
    final key = video.channelId.isNotEmpty
        ? video.channelId
        : video.channelName;
    if (isSubscribed(key)) {
      state = state
          .where(
            (c) =>
                c.channelId.toLowerCase() != key.toLowerCase() &&
                c.channelName.toLowerCase() != video.channelName.toLowerCase(),
          )
          .toList();
    } else {
      state = [
        YouTubeSubscribedChannel(
          channelId: key,
          channelName: video.channelName,
          channelHandle: video.displayHandle,
          avatarUrl: video.channelAvatarUrl,
        ),
        ...state,
      ];
    }
    _save();
  }
}

final youtubeSubscriptionsProvider =
    StateNotifierProvider<
      YouTubeSubscriptionsNotifier,
      List<YouTubeSubscribedChannel>
    >((ref) {
      return YouTubeSubscriptionsNotifier();
    });

/// Persists bookmarked / saved YouTube video IDs.
class YouTubeSavedVideosNotifier extends StateNotifier<Set<String>> {
  static const String _hiveKey = 'youtube_saved_videos_v1';

  YouTubeSavedVideosNotifier() : super(const {}) {
    _load();
  }

  void _load() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      final box = Hive.box(AppConstants.settingsBox);
      final raw = box.get(_hiveKey);
      if (raw is List) {
        state = raw.map((e) => e.toString()).toSet();
      }
    } catch (_) {}
  }

  bool toggleSaved(String videoId) {
    final next = Set<String>.from(state);
    final added = !next.contains(videoId);
    if (added) {
      next.add(videoId);
    } else {
      next.remove(videoId);
    }
    state = next;
    try {
      if (Hive.isBoxOpen(AppConstants.settingsBox)) {
        Hive.box(AppConstants.settingsBox).put(_hiveKey, state.toList());
      }
    } catch (_) {}
    return added;
  }
}

final youtubeSavedVideosProvider =
    StateNotifierProvider<YouTubeSavedVideosNotifier, Set<String>>((ref) {
      return YouTubeSavedVideosNotifier();
    });

/// Represents an active YouTube Picture-in-Picture (PiP) mini-player session
/// so the user can keep watching a video while browsing Home or searching for other videos.
class YouTubePipSession {
  final YouTubeVideoDetail detail;
  final Player? player;
  final VideoController? videoController;
  final String? loadedStreamUrl;
  final String selectedQuality;
  final double playbackSpeed;
  final Duration position;
  final Duration bufferedPosition;
  final Duration duration;
  final bool isPlaying;

  const YouTubePipSession({
    required this.detail,
    this.player,
    this.videoController,
    this.loadedStreamUrl,
    this.selectedQuality = 'Auto',
    this.playbackSpeed = 1.0,
    this.position = Duration.zero,
    this.bufferedPosition = Duration.zero,
    this.duration = Duration.zero,
    this.isPlaying = true,
  });

  double get progress {
    if (duration.inMilliseconds <= 0) return 0.0;
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  double get bufferedProgress {
    if (duration.inMilliseconds <= 0) return 0.0;
    final raw =
        (bufferedPosition.inMilliseconds / duration.inMilliseconds)
            .clamp(0.0, 1.0);
    return raw < progress ? progress : raw;
  }

  YouTubePipSession copyWith({
    YouTubeVideoDetail? detail,
    Duration? position,
    Duration? bufferedPosition,
    Duration? duration,
    bool? isPlaying,
  }) {
    return YouTubePipSession(
      detail: detail ?? this.detail,
      player: player,
      videoController: videoController,
      loadedStreamUrl: loadedStreamUrl,
      selectedQuality: selectedQuality,
      playbackSpeed: playbackSpeed,
      position: position ?? this.position,
      bufferedPosition: bufferedPosition ?? this.bufferedPosition,
      duration: duration ?? this.duration,
      isPlaying: isPlaying ?? this.isPlaying,
    );
  }
}

/// Manages the active YouTube Picture-in-Picture (PiP) mini-player session.
class YouTubePipNotifier extends StateNotifier<YouTubePipSession?> {
  YouTubePipNotifier() : super(null);

  StreamSubscription<bool>? _playingSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _bufferSub;
  StreamSubscription<Duration>? _durSub;

  void _cancelSubs() {
    _playingSub?.cancel();
    _playingSub = null;
    _posSub?.cancel();
    _posSub = null;
    _bufferSub?.cancel();
    _bufferSub = null;
    _durSub?.cancel();
    _durSub = null;
  }

  /// Transfers an active playback session from `YouTubePlayerScreen` into the
  /// persistent PiP mini-player dock on `YouTubeHomeScreen`.
  void enterPip({
    required YouTubeVideoDetail detail,
    Player? player,
    VideoController? videoController,
    String? loadedStreamUrl,
    String selectedQuality = 'Auto',
    double playbackSpeed = 1.0,
    Duration position = Duration.zero,
    Duration bufferedPosition = Duration.zero,
    Duration duration = Duration.zero,
    bool isPlaying = true,
  }) {
    _cancelSubs();
    final oldPlayer = state?.player;
    if (oldPlayer != null && oldPlayer != player) {
      oldPlayer.dispose();
    }

    state = YouTubePipSession(
      detail: detail,
      player: player,
      videoController: videoController,
      loadedStreamUrl: loadedStreamUrl,
      selectedQuality: selectedQuality,
      playbackSpeed: playbackSpeed,
      position: position,
      bufferedPosition: bufferedPosition,
      duration: duration,
      isPlaying: isPlaying,
    );

    if (player != null) {
      _playingSub = player.stream.playing.listen((playing) {
        if (state != null) {
          state = state!.copyWith(isPlaying: playing);
        }
      });
      _posSub = player.stream.position.listen((pos) {
        if (state != null) {
          state = state!.copyWith(position: pos);
        }
      });
      _bufferSub = player.stream.buffer.listen((buf) {
        if (state != null) {
          state = state!.copyWith(bufferedPosition: buf);
        }
      });
      _durSub = player.stream.duration.listen((dur) {
        if (state != null) {
          state = state!.copyWith(duration: dur);
        }
      });
    }
  }

  /// Toggles play/pause on the active PiP mini-player.
  void togglePlayPause() {
    final current = state;
    if (current == null) return;
    current.player?.playOrPause();
    state = current.copyWith(isPlaying: !current.isPlaying);
  }

  /// Explicitly plays or pauses the active PiP mini-player.
  void setPlaying(bool play) {
    final current = state;
    if (current == null) return;
    if (play) {
      current.player?.play();
    } else {
      current.player?.pause();
    }
    state = current.copyWith(isPlaying: play);
  }

  /// Seeks relative to the active PiP playback position (e.g. +/-10s from notification).
  void seekBy(Duration delta) {
    final current = state;
    if (current == null) return;
    final rawTarget = current.position + delta;
    final clamped = rawTarget.isNegative
        ? Duration.zero
        : (current.duration > Duration.zero && rawTarget > current.duration
              ? current.duration
              : rawTarget);
    current.player?.seek(clamped);
    state = current.copyWith(position: clamped);
  }

  /// If [videoId] matches the active PiP session, detaches and returns the live
  /// session so `YouTubePlayerScreen` can resume it seamlessly without reloading.
  /// If [videoId] is a different video, closes and disposes the old PiP session.
  YouTubePipSession? claimOrCloseForVideo(String videoId) {
    final current = state;
    if (current == null) return null;
    if (current.detail.video.videoId == videoId) {
      _cancelSubs();
      state = null;
      return current;
    }
    closePip();
    return null;
  }

  /// Stops and disposes the active PiP mini-player session.
  void closePip() {
    _cancelSubs();
    final oldPlayer = state?.player;
    state = null;
    oldPlayer?.dispose();
    YouTubeMediaNotificationService.instance.dismiss();
  }

  @override
  void dispose() {
    closePip();
    super.dispose();
  }
}

final youtubePipProvider =
    StateNotifierProvider<YouTubePipNotifier, YouTubePipSession?>((ref) {
      return YouTubePipNotifier();
    });
