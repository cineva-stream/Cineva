import '../../../../core/localization/app_language.dart';
import '../../../profile/domain/entities/watch_insights.dart';

/// Selectable time period for Cineva Story playback & recap generation.
enum StoryPeriod {
  thisMonth,
  lastMonth,
  thisYear,
  allTime;

  static StoryPeriod fromKey(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'thismonth':
      case 'this_month':
        return StoryPeriod.thisMonth;
      case 'lastmonth':
      case 'last_month':
        return StoryPeriod.lastMonth;
      case 'thisyear':
      case 'this_year':
        return StoryPeriod.thisYear;
      case 'alltime':
      case 'all_time':
      default:
        return StoryPeriod.allTime;
    }
  }

  String get wireKey {
    switch (this) {
      case StoryPeriod.thisMonth:
        return 'thisMonth';
      case StoryPeriod.lastMonth:
        return 'lastMonth';
      case StoryPeriod.thisYear:
        return 'thisYear';
      case StoryPeriod.allTime:
        return 'allTime';
    }
  }
}

/// Viewer's dominant time-of-day watching personality.
enum WatchChronotype {
  earlyBird, // 05:00 - 11:59
  afternoonBinger, // 12:00 - 17:59
  primeTimeWatcher, // 18:00 - 21:59
  nightOwl, // 22:00 - 00:59
  midnightMarathoner; // 01:00 - 04:59

  static WatchChronotype fromHour(int hour) {
    final h = hour % 24;
    if (h >= 5 && h < 12) return WatchChronotype.earlyBird;
    if (h >= 12 && h < 18) return WatchChronotype.afternoonBinger;
    if (h >= 18 && h < 22) return WatchChronotype.primeTimeWatcher;
    if (h >= 22 || h == 0) return WatchChronotype.nightOwl;
    return WatchChronotype.midnightMarathoner;
  }

  String localizedTitle(AppLanguage lang) {
    switch (this) {
      case WatchChronotype.earlyBird:
        if (lang.isHindi) return 'सुबह के दर्शक';
        return lang.isIndonesian ? 'Penonton Pagi' : 'Early Bird';
      case WatchChronotype.afternoonBinger:
        if (lang.isHindi) return 'दोपहर के शौकीन';
        return lang.isIndonesian ? 'Santai Sore' : 'Afternoon Binger';
      case WatchChronotype.primeTimeWatcher:
        if (lang.isHindi) return 'प्राइम टाइम व्यूअर';
        return lang.isIndonesian ? 'Penikmat Prime Time' : 'Prime Time Watcher';
      case WatchChronotype.nightOwl:
        if (lang.isHindi) return 'नाइट आउल';
        return lang.isIndonesian ? 'Night Owl' : 'Night Owl';
      case WatchChronotype.midnightMarathoner:
        if (lang.isHindi) return 'मिडनाइट मैराथनर';
        return lang.isIndonesian
            ? 'Maraton Tengah Malam'
            : 'Midnight Marathoner';
    }
  }

  String localizedSubtitle(AppLanguage lang) {
    switch (this) {
      case WatchChronotype.earlyBird:
        if (lang.isHindi) return 'सुबह की कॉफी और सिनेमा आपकी पसंद है।';
        return lang.isIndonesian
            ? 'Mulai hari dengan cerita seru memang tak ada lawannya.'
            : 'Starting the morning with great cinema is your superpower.';
      case WatchChronotype.afternoonBinger:
        if (lang.isHindi) return 'दोपहर की फुर्सत में स्क्रीन आपका सबसे अच्छा साथी है।';
        return lang.isIndonesian
            ? 'Waktu luang siang hingga sore selalu hangat bersama tontonan favorit.'
            : 'Your afternoons belong to cozy screens and great stories.';
      case WatchChronotype.primeTimeWatcher:
        if (lang.isHindi) return 'दिन भर की थकान के बाद शाम का सिनेमा आपका सुकून है।';
        return lang.isIndonesian
            ? 'Setelah seharian beraktivitas, malam adalah waktu terbaikmu melepas penat.'
            : 'Unwinding after a long day right on prime-time schedule.';
      case WatchChronotype.nightOwl:
        if (lang.isHindi) return 'जब दुनिया सोती है, आपकी स्क्रीन जागती है।';
        return lang.isIndonesian
            ? 'Saat dunia mulai sunyi, layar Cineva justru baru menyala.'
            : 'When the world winds down, your screen lights up.';
      case WatchChronotype.midnightMarathoner:
        if (lang.isHindi) return '"बस एक और एपिसोड" आपकी सबसे मशहूर लाइन है।';
        return lang.isIndonesian
            ? '"Satu episode lagi" pasti jadi kalimat favoritmu lewat tengah malam.'
            : '"Just one more episode" is practically your midnight motto.';
    }
  }
}

/// Ordered slide chapter identifiers in Cineva Story.
enum StorySlideType {
  intro,
  duration,
  chronotype,
  searchJourney,
  genreDna,
  topTitles,
  summaryCard,
}

/// Persisted lightweight search activity record.
class StorySearchLogEntry {
  final String query;
  final DateTime timestamp;

  const StorySearchLogEntry({
    required this.query,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
        'query': query,
        'timestamp': timestamp.toIso8601String(),
      };

  factory StorySearchLogEntry.fromJson(Map<dynamic, dynamic> json) {
    return StorySearchLogEntry(
      query: (json['query'] ?? '').toString().trim(),
      timestamp: DateTime.tryParse((json['timestamp'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

/// Persisted lightweight watch session record for accurate peak-hour & period analytics.
class StoryWatchSessionEntry {
  final int mediaId;
  final String mediaType;
  final String title;
  final int watchedMs;
  final DateTime startedAt;

  const StoryWatchSessionEntry({
    required this.mediaId,
    required this.mediaType,
    required this.title,
    required this.watchedMs,
    required this.startedAt,
  });

  Map<String, dynamic> toJson() => {
        'mediaId': mediaId,
        'mediaType': mediaType,
        'title': title,
        'watchedMs': watchedMs,
        'startedAt': startedAt.toIso8601String(),
      };

  factory StoryWatchSessionEntry.fromJson(Map<dynamic, dynamic> json) {
    return StoryWatchSessionEntry(
      mediaId: (json['mediaId'] as num?)?.toInt() ?? 0,
      mediaType: (json['mediaType'] ?? 'movie').toString(),
      title: (json['title'] ?? '').toString(),
      watchedMs: (json['watchedMs'] as num?)?.toInt() ?? 0,
      startedAt: DateTime.tryParse((json['startedAt'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

/// Aggregated keyword search count for Slide 4 (Search Journey).
class SearchTermStat {
  final String displayTerm;
  final int count;

  const SearchTermStat({
    required this.displayTerm,
    required this.count,
  });
}

/// Complete, immutable computed Cineva Story dataset for a chosen [StoryPeriod].
class CinevaStoryData {
  final StoryPeriod period;
  final DateTime periodStart;
  final DateTime periodEnd;
  final String userName;
  final String username;

  /// Core watch metrics for this period.
  final int totalWatchTimeMs;
  final int moviesCount;
  final int tvSeriesCount;
  final int episodesCount;
  final int activeDaysCount;
  final int longestStreakDays;
  final int estimatedTicketsSaved;

  /// Averages: per active day & per watched title/episode.
  final int avgMinutesPerActiveDay;
  final int avgMinutesPerSession;

  /// Chronotype & rhythm metrics.
  final WatchChronotype chronotype;
  final int peakWatchHour; // 0..23
  final int peakHourSharePercent; // 0..100
  final int favoriteWeekdayIndex; // 0 (Mon) .. 6 (Sun)
  final List<int> weeklyMinutesByWeekday; // len 7

  /// Search journey metrics.
  final int totalSearchesCount;
  final int uniqueSearchesCount;
  final List<SearchTermStat> topSearches;

  /// Genre DNA & Top watched titles.
  final List<GenreDistributionItem> topGenres;
  final List<TopWatchedTitleItem> topTitles;
  final String? heroBackdropPath;

  /// Persona rank derived from period/overall watch hours (1..5).
  final int personaLevel;
  final String personaTitle;

  /// Adaptive ordered slides (automatically skips empty optional slides).
  final List<StorySlideType> activeSlides;

  const CinevaStoryData({
    required this.period,
    required this.periodStart,
    required this.periodEnd,
    required this.userName,
    required this.username,
    required this.totalWatchTimeMs,
    required this.moviesCount,
    required this.tvSeriesCount,
    required this.episodesCount,
    required this.activeDaysCount,
    required this.longestStreakDays,
    required this.estimatedTicketsSaved,
    required this.avgMinutesPerActiveDay,
    required this.avgMinutesPerSession,
    required this.chronotype,
    required this.peakWatchHour,
    required this.peakHourSharePercent,
    required this.favoriteWeekdayIndex,
    required this.weeklyMinutesByWeekday,
    required this.totalSearchesCount,
    required this.uniqueSearchesCount,
    required this.topSearches,
    required this.topGenres,
    required this.topTitles,
    this.heroBackdropPath,
    required this.personaLevel,
    required this.personaTitle,
    required this.activeSlides,
  });

  int get totalWatchedEntries => moviesCount + episodesCount;
  int get totalMinutes => (totalWatchTimeMs / 60000).round();
  int get totalHours => totalMinutes ~/ 60;
  int get remainingMinutes => totalMinutes % 60;
  bool get hasEnoughData => totalWatchedEntries > 0 && totalWatchTimeMs > 0;
  bool get hasSearchData => topSearches.isNotEmpty && totalSearchesCount > 0;

  String get formattedPeakHour {
    final start = peakWatchHour.toString().padLeft(2, '0');
    final end = ((peakWatchHour + 1) % 24).toString().padLeft(2, '0');
    return '$start:00 – $end:00';
  }

  String formattedTotalDuration(AppLanguage lang) {
    final h = totalHours;
    final m = remainingMinutes;
    if (lang.isHindi) {
      if (h == 0) return '$m मिनट';
      if (m == 0) return '$h घंटे';
      return '$h घं $m मि';
    }
    if (lang.isIndonesian) {
      if (h == 0) return '$m menit';
      if (m == 0) return '$h jam';
      return '${h}j ${m}m';
    }
    if (h == 0) return '$m min';
    if (m == 0) return '${h}h';
    return '${h}h ${m}m';
  }

  String formattedMinutes(int minutes, AppLanguage lang) {
    final safe = minutes < 1 ? 1 : minutes;
    final h = safe ~/ 60;
    final m = safe % 60;
    if (lang.isHindi) {
      if (h == 0) return '$m मि';
      if (m == 0) return '$h घं';
      return '$hघं $mमि';
    }
    if (lang.isIndonesian) {
      if (h == 0) return '$m mnt';
      if (m == 0) return '${h}j';
      return '${h}j ${m}m';
    }
    if (h == 0) return '$m min';
    if (m == 0) return '${h}h';
    return '${h}h ${m}m';
  }
}
