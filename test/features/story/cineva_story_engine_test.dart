import 'package:cineva/features/backup/domain/models/cineva_backup_payload.dart';
import 'package:cineva/features/history/data/models/watch_history_item.dart';
import 'package:cineva/features/profile/domain/models/user_profile.dart';
import 'package:cineva/features/story/data/services/story_event_config_service.dart';
import 'package:cineva/features/story/domain/models/cineva_story_models.dart';
import 'package:cineva/features/story/presentation/providers/cineva_story_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final sampleProfile = UserProfile(
    name: 'Wisnu',
    username: 'wisnu_cinema',
    avatarId: 'avatar_popcorn',
    createdAt: DateTime(2025, 1, 1),
    isConfigured: true,
  );

  final sampleNow = DateTime(2026, 12, 18, 22, 30);

  WatchHistoryItem makeMovie({
    required int id,
    required String title,
    required int watchedMinutes,
    required DateTime watchedAt,
  }) {
    final ms = watchedMinutes * 60 * 1000;
    return WatchHistoryItem(
      id: id,
      mediaType: 'movie',
      title: title,
      positionMs: ms,
      durationMs: ms,
      lastWatchedAt: watchedAt,
      isCompleted: true,
      voteAverage: 8.4,
    );
  }

  group('computeCinevaStory Engine Tests', () {
    test('Computes totals, averages, nightOwl chronotype, searches & 7 slides', () {
      final history = [
        makeMovie(
          id: 101,
          title: 'Interstellar',
          watchedMinutes: 160,
          watchedAt: DateTime(2026, 12, 10, 22, 15),
        ),
        makeMovie(
          id: 102,
          title: 'Dune: Part Two',
          watchedMinutes: 140,
          watchedAt: DateTime(2026, 12, 11, 23, 5),
        ),
        // Last month movie (should be excluded for thisMonth)
        makeMovie(
          id: 103,
          title: 'Oppenheimer',
          watchedMinutes: 180,
          watchedAt: DateTime(2026, 11, 15, 20, 0),
        ),
      ];

      final searchLogs = [
        StorySearchLogEntry(
          query: 'Interstellar',
          timestamp: DateTime(2026, 12, 10, 22, 0),
        ),
        StorySearchLogEntry(
          query: 'interstellar',
          timestamp: DateTime(2026, 12, 12, 19, 0),
        ),
        StorySearchLogEntry(
          query: 'Dune',
          timestamp: DateTime(2026, 12, 11, 22, 50),
        ),
      ];

      final story = computeCinevaStory(
        period: StoryPeriod.thisMonth,
        history: history,
        watchlist: const [],
        profile: sampleProfile,
        searchLogs: searchLogs,
        now: sampleNow,
      );

      expect(story.hasEnoughData, isTrue);
      expect(story.moviesCount, 2);
      expect(story.totalMinutes, 300); // 160 + 140
      expect(story.avgMinutesPerActiveDay, 150); // 300 / 2 days
      expect(story.avgMinutesPerSession, 150); // 300 / 2 titles
      expect(story.chronotype, WatchChronotype.nightOwl);
      expect(story.totalSearchesCount, 3);
      expect(story.topSearches.first.displayTerm.toLowerCase(), 'interstellar');
      expect(story.topSearches.first.count, 2);
      expect(story.topTitles.first.title, 'Interstellar');
      expect(story.activeSlides, [
        StorySlideType.intro,
        StorySlideType.duration,
        StorySlideType.chronotype,
        StorySlideType.searchJourney,
        StorySlideType.genreDna,
        StorySlideType.topTitles,
        StorySlideType.summaryCard,
      ]);
    });

    test('Adaptively skips searchJourney slide when search logs are empty', () {
      final history = [
        makeMovie(
          id: 201,
          title: 'The Dark Knight',
          watchedMinutes: 150,
          watchedAt: DateTime(2026, 12, 12, 14, 0),
        ),
      ];

      final story = computeCinevaStory(
        period: StoryPeriod.thisMonth,
        history: history,
        watchlist: const [],
        profile: sampleProfile,
        now: sampleNow,
      );

      expect(story.hasEnoughData, isTrue);
      expect(story.hasSearchData, isFalse);
      expect(story.chronotype, WatchChronotype.afternoonBinger);
      expect(story.activeSlides.contains(StorySlideType.searchJourney), isFalse);
      expect(story.activeSlides.first, StorySlideType.intro);
      expect(story.activeSlides.last, StorySlideType.summaryCard);
    });

    test('Returns empty state (hasEnoughData=false) when period has 0 watches', () {
      final story = computeCinevaStory(
        period: StoryPeriod.thisMonth,
        history: [
          makeMovie(
            id: 301,
            title: 'Old Movie',
            watchedMinutes: 100,
            watchedAt: DateTime(2025, 4, 1, 20, 0),
          ),
        ],
        watchlist: const [],
        profile: sampleProfile,
        now: sampleNow,
      );

      expect(story.hasEnoughData, isFalse);
      expect(story.activeSlides, isEmpty);
    });

    test('Classifies all 5 WatchChronotype time buckets accurately', () {
      expect(WatchChronotype.fromHour(7), WatchChronotype.earlyBird);
      expect(WatchChronotype.fromHour(14), WatchChronotype.afternoonBinger);
      expect(WatchChronotype.fromHour(20), WatchChronotype.primeTimeWatcher);
      expect(WatchChronotype.fromHour(23), WatchChronotype.nightOwl);
      expect(WatchChronotype.fromHour(0), WatchChronotype.nightOwl);
      expect(WatchChronotype.fromHour(2), WatchChronotype.midnightMarathoner);
    });
  });

  group('StoryEventConfigService Hybrid Resolver Tests', () {
    test('Local calendar triggers monthly recap on days 1-5 and annual recap Dec 15-31', () {
      final monthly = StoryEventConfigService.computeLocalCalendarEvent(
        DateTime(2026, 5, 3),
      );
      expect(monthly, isNotNull);
      expect(monthly!.eventId, 'monthly_2026_04');
      expect(monthly.period, StoryPeriod.lastMonth);

      final yearly = StoryEventConfigService.computeLocalCalendarEvent(
        DateTime(2026, 12, 20),
      );
      expect(yearly, isNotNull);
      expect(yearly!.eventId, 'yearly_2026');
      expect(yearly.period, StoryPeriod.thisYear);

      final midMonth = StoryEventConfigService.computeLocalCalendarEvent(
        DateTime(2026, 6, 18),
      );
      expect(midMonth, isNull);
    });

    test('Remote Firebase override takes priority over local calendar and respects dismissal', () async {
      final remoteData = {
        'active': true,
        'eventId': 'special_eid_2026',
        'period': 'allTime',
        'titleId': 'Story Lebaran 2026 Siap!',
        'subtitleId': 'Kilas balik tontonan liburanmu.',
        'titleEn': 'Holiday Story 2026 Ready!',
        'subtitleEn': 'Relive your holiday watches.',
      };

      final resolved = await StoryEventConfigService.resolveActiveEvent(
        now: DateTime(2026, 6, 18),
        remoteFetcher: () async => remoteData,
        dismissedIds: const {},
      );
      expect(resolved, isNotNull);
      expect(resolved!.isRemoteOverride, isTrue);
      expect(resolved.eventId, 'special_eid_2026');
      expect(resolved.period, StoryPeriod.allTime);

      // Dismissing this exact eventId hides it
      final dismissedResult = await StoryEventConfigService.resolveActiveEvent(
        now: DateTime(2026, 6, 18),
        remoteFetcher: () async => remoteData,
        dismissedIds: const {'special_eid_2026'},
      );
      expect(dismissedResult, isNull);
    });

    test('Remote suppressLocal=true disables local calendar fallback', () async {
      final resolved = await StoryEventConfigService.resolveActiveEvent(
        now: DateTime(2026, 12, 20),
        remoteFetcher: () async => {
          'active': false,
          'suppressLocal': true,
        },
        dismissedIds: const {},
      );
      expect(resolved, isNull);
    });
  });

  group('CinevaBackupPayload Story Log Backward-Compatibility Tests', () {
    test('Parses legacy backup JSON without Story logs cleanly', () {
      final legacyJson = {
        'magic': CinevaBackupPayload.magicIdentifier,
        'version': 1,
        'appVersion': '1.2.4',
        'exportedAt': DateTime(2026, 12, 10).toIso8601String(),
        'profile': {
          'name': 'Wisnu',
          'username': 'wisnu',
          'avatarId': 'avatar_popcorn',
          'createdAt': DateTime(2025, 1, 1).toIso8601String(),
          'isConfigured': true,
        },
        'watchlist': [],
        'watchHistory': [],
        'settings': {},
        'searchHistory': ['Inception'],
      };

      final parsed = CinevaBackupPayload.fromJson(legacyJson);
      expect(parsed.searchHistory, ['Inception']);
      expect(parsed.storySearchLog, isEmpty);
      expect(parsed.storyWatchSessions, isEmpty);
    });

    test('Round-trips storySearchLog and storyWatchSessions losslessly', () {
      final original = CinevaBackupPayload(
        appVersion: '1.2.5',
        exportedAt: DateTime(2026, 12, 15, 11, 0),
        profile: sampleProfile,
        watchlist: const [],
        watchHistory: const [],
        settings: const {},
        searchHistory: const ['Dune'],
        storySearchLog: [
          StorySearchLogEntry(
            query: 'Dune',
            timestamp: DateTime(2026, 12, 14, 21, 0),
          ),
        ],
        storyWatchSessions: [
          StoryWatchSessionEntry(
            mediaId: 101,
            mediaType: 'movie',
            title: 'Interstellar',
            watchedMs: 5400000,
            startedAt: DateTime(2026, 12, 14, 22, 0),
          ),
        ],
      );

      final restored =
          CinevaBackupPayload.fromEncodedString(original.toEncodedString());
      expect(restored.storySearchLog.length, 1);
      expect(restored.storySearchLog.first.query, 'Dune');
      expect(restored.storyWatchSessions.length, 1);
      expect(restored.storyWatchSessions.first.title, 'Interstellar');
    });
  });
}
