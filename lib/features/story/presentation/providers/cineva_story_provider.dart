import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/app_language.dart';
import '../../../history/data/models/watch_history_item.dart';
import '../../../history/data/repositories/watch_history_repository.dart';
import '../../../profile/domain/models/user_profile.dart';
import '../../../profile/presentation/providers/profile_provider.dart';
import '../../../profile/presentation/providers/watch_insights_provider.dart';
import '../../../search/presentation/providers/search_history_provider.dart';
import '../../../watchlist/data/watchlist_repository.dart';
import '../../data/services/story_activity_tracker.dart';
import '../../domain/models/cineva_story_models.dart';

/// Currently selected period for the Story preview/player.
final selectedStoryPeriodProvider = StateProvider<StoryPeriod>(
  (ref) => StoryPeriod.allTime,
);

/// Computes [CinevaStoryData] reactively for a requested [StoryPeriod].
final cinevaStoryProvider =
    Provider.family<CinevaStoryData, StoryPeriod>((ref, period) {
  final history = ref.watch(watchHistoryProvider);
  final watchlist = ref.watch(watchlistProvider);
  final profile = ref.watch(userProfileProvider);
  final recentSearches = ref.watch(searchHistoryProvider);
  final searchLogs = StoryActivityTracker.getSearchLogs();
  final watchSessions = StoryActivityTracker.getWatchSessions();

  return computeCinevaStory(
    period: period,
    history: history,
    watchlist: watchlist,
    profile: profile,
    searchLogs: searchLogs,
    fallbackRecentSearches: recentSearches,
    watchSessions: watchSessions,
    now: DateTime.now(),
  );
});

/// Resolves the inclusive `[start, end]` date range for [period] given [now].
(DateTime, DateTime) resolveStoryPeriodBounds(
  StoryPeriod period,
  DateTime now,
) {
  switch (period) {
    case StoryPeriod.thisMonth:
      final start = DateTime(now.year, now.month, 1);
      final end = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
      return (start, end);
    case StoryPeriod.lastMonth:
      final prevStart = DateTime(now.year, now.month - 1, 1);
      final prevEnd = DateTime(now.year, now.month, 0, 23, 59, 59);
      return (prevStart, prevEnd);
    case StoryPeriod.thisYear:
      final start = DateTime(now.year, 1, 1);
      final end = DateTime(now.year, 12, 31, 23, 59, 59);
      return (start, end);
    case StoryPeriod.allTime:
      final start = DateTime(2020, 1, 1);
      final end = DateTime(now.year, now.month, now.day, 23, 59, 59);
      return (start, end);
  }
}

/// Pure function building a complete, adaptive [CinevaStoryData] for [period].
CinevaStoryData computeCinevaStory({
  required StoryPeriod period,
  required List<WatchHistoryItem> history,
  required List<WatchlistItem> watchlist,
  required UserProfile profile,
  List<StorySearchLogEntry> searchLogs = const [],
  List<String> fallbackRecentSearches = const [],
  List<StoryWatchSessionEntry> watchSessions = const [],
  DateTime? now,
}) {
  final referenceNow = now ?? DateTime.now();
  final (periodStart, periodEnd) = resolveStoryPeriodBounds(period, referenceNow);

  bool inPeriod(DateTime dt) {
    if (period == StoryPeriod.allTime) return true;
    return !dt.isBefore(periodStart) && !dt.isAfter(periodEnd);
  }

  // 1. Filter watch history, watchlist, sessions & searches to the chosen period
  final periodHistory =
      history.where((item) => inPeriod(item.lastWatchedAt)).toList();
  final periodWatchlist =
      watchlist.where((item) => inPeriod(item.addedAt)).toList();
  final periodSessions =
      watchSessions.where((s) => inPeriod(s.startedAt)).toList();
  final periodSearches =
      searchLogs.where((s) => inPeriod(s.timestamp)).toList();

  // 2. Reuse Cineva's canonical watch insights aggregator for consistent totals,
  // multi-season TV estimation, genre DNA, top titles & persona rank.
  final insights = computeWatchInsights(
    history: periodHistory,
    watchlist: periodWatchlist,
    profile: profile,
  );

  // 3. Averages: per active day & per watched entry
  final totalMinutes = insights.totalMinutes;
  final activeDays = math.max(1, insights.activeDaysCount);
  final avgMinutesPerActiveDay =
      totalMinutes > 0 ? math.max(1, (totalMinutes / activeDays).round()) : 0;

  final sessionDenominator = math.max(
    1,
    periodSessions.isNotEmpty
        ? periodSessions.length
        : insights.totalTitlesAndEpisodes,
  );
  final avgMinutesPerSession = totalMinutes > 0
      ? math.max(1, (totalMinutes / sessionDenominator).round())
      : 0;

  // 4. Peak Watch Hour & Chronotype (uses session timestamps + history timestamps)
  final hourCounts = List<int>.filled(24, 0);
  int totalHourSamples = 0;

  if (periodSessions.isNotEmpty) {
    for (final s in periodSessions) {
      hourCounts[s.startedAt.hour % 24]++;
      totalHourSamples++;
    }
  } else {
    for (final item in periodHistory) {
      hourCounts[item.lastWatchedAt.hour % 24]++;
      totalHourSamples++;
    }
  }

  int peakHour = 21; // default evening
  int peakHourCount = 0;
  for (int h = 0; h < 24; h++) {
    if (hourCounts[h] > peakHourCount) {
      peakHourCount = hourCounts[h];
      peakHour = h;
    }
  }

  // Group into the 5 chronotype buckets to find dominant bucket share
  final bucketCounts = <WatchChronotype, int>{
    for (final c in WatchChronotype.values) c: 0,
  };
  for (int h = 0; h < 24; h++) {
    if (hourCounts[h] == 0) continue;
    final bucket = WatchChronotype.fromHour(h);
    bucketCounts[bucket] = (bucketCounts[bucket] ?? 0) + hourCounts[h];
  }

  WatchChronotype dominantChronotype = WatchChronotype.fromHour(peakHour);
  int dominantBucketCount = 0;
  for (final entry in bucketCounts.entries) {
    if (entry.value > dominantBucketCount) {
      dominantBucketCount = entry.value;
      dominantChronotype = entry.key;
    }
  }
  final peakSharePercent = totalHourSamples > 0
      ? ((dominantBucketCount / totalHourSamples) * 100).round().clamp(1, 100)
      : 0;

  // 5. Favorite weekday (0 Mon .. 6 Sun)
  int favWeekday = 5; // Saturday fallback
  int maxWeekdayMinutes = -1;
  for (int i = 0; i < insights.weeklyMinutesByWeekday.length; i++) {
    if (insights.weeklyMinutesByWeekday[i] > maxWeekdayMinutes) {
      maxWeekdayMinutes = insights.weeklyMinutesByWeekday[i];
      favWeekday = i;
    }
  }

  // 6. Search Journey aggregation (with fallback to recent searches for allTime)
  final searchCounts = <String, int>{};
  final searchDisplayCase = <String, String>{};

  if (periodSearches.isNotEmpty) {
    for (final entry in periodSearches) {
      final clean = entry.query.trim();
      if (clean.isEmpty) continue;
      final key = clean.toLowerCase();
      searchCounts[key] = (searchCounts[key] ?? 0) + 1;
      searchDisplayCase.putIfAbsent(key, () => clean);
    }
  } else if (period == StoryPeriod.allTime &&
      fallbackRecentSearches.isNotEmpty) {
    for (final q in fallbackRecentSearches) {
      final clean = q.trim();
      if (clean.isEmpty) continue;
      final key = clean.toLowerCase();
      searchCounts[key] = (searchCounts[key] ?? 0) + 1;
      searchDisplayCase.putIfAbsent(key, () => clean);
    }
  }

  final topSearches = searchCounts.entries
      .map(
        (e) => SearchTermStat(
          displayTerm: searchDisplayCase[e.key] ?? e.key,
          count: e.value,
        ),
      )
      .toList()
    ..sort((a, b) {
      final cmp = b.count.compareTo(a.count);
      return cmp != 0 ? cmp : a.displayTerm.compareTo(b.displayTerm);
    });

  final totalSearchesCount =
      searchCounts.values.fold<int>(0, (sum, c) => sum + c);

  // 7. Hero backdrop from #1 top watched title (if available in history)
  String? heroBackdrop;
  if (insights.topWatchedTitles.isNotEmpty) {
    final top1 = insights.topWatchedTitles.first;
    for (final h in periodHistory) {
      if (h.id == top1.id && h.mediaType == top1.mediaType) {
        heroBackdrop = h.backdropPath ?? h.posterPath;
        if (heroBackdrop != null && heroBackdrop.isNotEmpty) break;
      }
    }
    heroBackdrop ??= top1.posterPath;
  }

  // 8. Adaptive slide deck — skip slides whose underlying data is empty
  final hasEnoughWatchData =
      insights.totalTitlesAndEpisodes > 0 && insights.totalWatchTimeMs > 0;
  final slides = <StorySlideType>[];
  if (hasEnoughWatchData) {
    slides.add(StorySlideType.intro);
    slides.add(StorySlideType.duration);
    slides.add(StorySlideType.chronotype);
    if (topSearches.isNotEmpty) {
      slides.add(StorySlideType.searchJourney);
    }
    if (insights.topFlavors.isNotEmpty) {
      slides.add(StorySlideType.genreDna);
    }
    if (insights.topWatchedTitles.isNotEmpty) {
      slides.add(StorySlideType.topTitles);
    }
    slides.add(StorySlideType.summaryCard);
  }

  return CinevaStoryData(
    period: period,
    periodStart: periodStart,
    periodEnd: periodEnd,
    userName: profile.name.trim().isNotEmpty ? profile.name.trim() : 'Cinephile',
    username:
        profile.username.trim().isNotEmpty ? profile.username.trim() : 'cineva',
    totalWatchTimeMs: insights.totalWatchTimeMs,
    moviesCount: insights.moviesWatchedCount,
    tvSeriesCount: insights.tvSeriesWatchedCount,
    episodesCount: insights.episodesWatchedCount,
    activeDaysCount: insights.activeDaysCount,
    longestStreakDays: insights.activeDaysStreak,
    estimatedTicketsSaved: insights.estimatedTicketsSaved,
    avgMinutesPerActiveDay: avgMinutesPerActiveDay,
    avgMinutesPerSession: avgMinutesPerSession,
    chronotype: dominantChronotype,
    peakWatchHour: peakHour,
    peakHourSharePercent: peakSharePercent,
    favoriteWeekdayIndex: favWeekday,
    weeklyMinutesByWeekday: insights.weeklyMinutesByWeekday,
    totalSearchesCount: totalSearchesCount,
    uniqueSearchesCount: searchCounts.length,
    topSearches: topSearches.take(6).toList(),
    topGenres: insights.topFlavors,
    topTitles: insights.topWatchedTitles.take(3).toList(),
    heroBackdropPath: heroBackdrop,
    personaLevel: insights.personaLevel,
    personaTitle: insights.personaTitle(AppLanguage.en),
    activeSlides: slides,
  );
}
