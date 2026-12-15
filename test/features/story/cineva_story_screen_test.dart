import 'package:cineva/core/localization/app_language.dart';
import 'package:cineva/core/localization/app_language_provider.dart';
import 'package:cineva/features/profile/domain/entities/watch_insights.dart';
import 'package:cineva/features/story/data/services/story_event_config_service.dart';
import 'package:cineva/features/story/domain/models/cineva_story_models.dart';
import 'package:cineva/features/story/domain/models/story_event_config.dart';
import 'package:cineva/features/story/presentation/providers/cineva_story_provider.dart';
import 'package:cineva/features/story/presentation/screens/cineva_story_screen.dart';
import 'package:cineva/features/story/presentation/widgets/story_home_event_banner.dart';
import 'package:cineva/features/story/presentation/widgets/story_insights_cta_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _TestEventBannerNotifier extends StoryEventBannerNotifier {
  _TestEventBannerNotifier(StoryEventConfig? initial) {
    state = AsyncValue.data(initial);
  }

  @override
  Future<void> refresh() async {}

  @override
  Future<void> dismissCurrent() async {
    state = const AsyncValue.data(null);
  }
}

void main() {
  CinevaStoryData buildRichStoryData() {
    return CinevaStoryData(
      period: StoryPeriod.thisYear,
      periodStart: DateTime(2026, 1, 1),
      periodEnd: DateTime(2026, 12, 31),
      userName: 'Wisnu',
      username: 'wisnu_cinema',
      totalWatchTimeMs: 18 * 3600 * 1000 + 30 * 60 * 1000,
      moviesCount: 9,
      tvSeriesCount: 3,
      episodesCount: 24,
      activeDaysCount: 15,
      longestStreakDays: 6,
      estimatedTicketsSaved: 17,
      avgMinutesPerActiveDay: 74,
      avgMinutesPerSession: 42,
      chronotype: WatchChronotype.nightOwl,
      peakWatchHour: 22,
      peakHourSharePercent: 68,
      favoriteWeekdayIndex: 5,
      weeklyMinutesByWeekday: const [40, 35, 50, 60, 120, 210, 180],
      totalSearchesCount: 14,
      uniqueSearchesCount: 6,
      topSearches: const [
        SearchTermStat(displayTerm: 'Interstellar', count: 4),
        SearchTermStat(displayTerm: 'The Rookie', count: 3),
        SearchTermStat(displayTerm: 'Dune', count: 2),
      ],
      topGenres: const [
        GenreDistributionItem(
          labelId: 'Aksi & Petualangan',
          labelEn: 'Action & Adventure',
          labelHi: 'एक्शन और एडवेंचर',
          count: 14,
          percentage: 0.56,
        ),
        GenreDistributionItem(
          labelId: 'Fiksi Ilmiah',
          labelEn: 'Sci-Fi',
          labelHi: 'साइंस-फ़िक्शन',
          count: 8,
          percentage: 0.32,
        ),
      ],
      topTitles: const [
        TopWatchedTitleItem(
          id: 1,
          mediaType: 'tv',
          title: 'The Rookie',
          totalWatchedMs: 12 * 3600 * 1000,
          episodesCount: 18,
          latestSeason: 2,
          latestEpisode: 8,
        ),
        TopWatchedTitleItem(
          id: 2,
          mediaType: 'movie',
          title: 'Interstellar',
          totalWatchedMs: 3 * 3600 * 1000,
          episodesCount: 1,
        ),
      ],
      personaLevel: 3,
      personaTitle: 'Film Enthusiast',
      activeSlides: const [
        StorySlideType.intro,
        StorySlideType.duration,
        StorySlideType.chronotype,
        StorySlideType.searchJourney,
        StorySlideType.genreDna,
        StorySlideType.topTitles,
        StorySlideType.summaryCard,
      ],
    );
  }

  CinevaStoryData buildEmptyStoryData() {
    return CinevaStoryData(
      period: StoryPeriod.thisMonth,
      periodStart: DateTime(2026, 12, 1),
      periodEnd: DateTime(2026, 12, 31),
      userName: 'Wisnu',
      username: 'wisnu_cinema',
      totalWatchTimeMs: 0,
      moviesCount: 0,
      tvSeriesCount: 0,
      episodesCount: 0,
      activeDaysCount: 0,
      longestStreakDays: 0,
      estimatedTicketsSaved: 0,
      avgMinutesPerActiveDay: 0,
      avgMinutesPerSession: 0,
      chronotype: WatchChronotype.primeTimeWatcher,
      peakWatchHour: 21,
      peakHourSharePercent: 0,
      favoriteWeekdayIndex: 5,
      weeklyMinutesByWeekday: const [0, 0, 0, 0, 0, 0, 0],
      totalSearchesCount: 0,
      uniqueSearchesCount: 0,
      topSearches: const [],
      topGenres: const [],
      topTitles: const [],
      personaLevel: 1,
      personaTitle: 'Newcomer',
      activeSlides: const [],
    );
  }

  group('CinevaStoryScreen Widget Tests', () {
    testWidgets('Navigates all 7 slides via desktop keyboard and renders 3 languages', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer(
        overrides: [
          appLanguageProvider.overrideWith(
            (ref) => AppLanguageNotifier(AppLanguage.id),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: CinevaStoryScreen(
              initialPeriod: StoryPeriod.thisYear,
              storyDataOverride: buildRichStoryData(),
              enableAudio: false,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 900));

      // Slide 1 (Intro) in Indonesian + desktop keyboard hint
      expect(find.text('Hai Wisnu,'), findsOneWidget);
      expect(find.textContaining('Space Jeda'), findsOneWidget);

      // Advance to Slide 2 (Duration) — pump once to mount TweenAnimationBuilder, then let it finish
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1300));
      expect(find.text('WAKTU DI DEPAN LAYAR'), findsOneWidget);
      expect(find.text('18j 30m'), findsOneWidget);

      // Advance to Slide 3 (Chronotype)
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.text('Night Owl'), findsOneWidget);

      // Advance to Slide 4 (Search Journey)
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.text('JEJAK PENCARIANMU'), findsOneWidget);
      expect(find.text('“Interstellar”'), findsOneWidget);

      // Advance to Slide 5 (Genre DNA)
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.text('DNA GENRE KAMU'), findsOneWidget);

      // Advance to Slide 6 (Top Titles)
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.text('The Rookie'), findsOneWidget);

      // Advance to Slide 7 (Summary Card)
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.text('Film Enthusiast'), findsOneWidget);
      expect(find.text('Putar Ulang'), findsOneWidget);

      // Switch to English & Hindi on summary slide
      await container
          .read(appLanguageProvider.notifier)
          .setLanguage(AppLanguage.en);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Replay'), findsOneWidget);

      await container
          .read(appLanguageProvider.notifier)
          .setLanguage(AppLanguage.hi);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('फिर चलाएँ'), findsOneWidget);

      // Pause toggle via Space key shows pause icon in chrome pill
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    });

    testWidgets('Shows friendly empty preview when user has 0 watches', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appLanguageProvider.overrideWith(
              (ref) => AppLanguageNotifier(AppLanguage.id),
            ),
          ],
          child: MaterialApp(
            home: CinevaStoryScreen(
              initialPeriod: StoryPeriod.thisMonth,
              storyDataOverride: buildEmptyStoryData(),
              enableAudio: false,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Ceritamu Baru Akan Dimulai!'), findsOneWidget);
      expect(find.text('Mulai Jelajahi'), findsOneWidget);
    });
  });

  group('Story Entry Point Widgets Tests', () {
    testWidgets('StoryInsightsCtaCard renders period selector chips and updates selection', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          appLanguageProvider.overrideWith(
            (ref) => AppLanguageNotifier(AppLanguage.id),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: StoryInsightsCtaCard()),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Putar Cineva Story'), findsOneWidget);
      expect(find.text('Bulan Ini'), findsOneWidget);
      expect(find.text('Tahun Ini'), findsOneWidget);

      await tester.tap(find.text('Tahun Ini'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(container.read(selectedStoryPeriodProvider), StoryPeriod.thisYear);
    });

    testWidgets('StoryHomeEventBanner displays active event and dismisses cleanly', (
      tester,
    ) async {
      const mockEvent = StoryEventConfig(
        eventId: 'yearly_2026',
        period: StoryPeriod.thisYear,
        titleId: 'Perjalanan Sinema 2026-mu Siap!',
        subtitleId: 'Lihat tontonan, pencarian & total jam layarmu.',
        titleEn: 'Your 2026 Cinema Story is Ready!',
        subtitleEn: 'Relive your top titles & hours.',
        titleHi: 'आपकी 2026 स्टोरी तैयार है!',
        subtitleHi: 'अपनी पसंदीदा फ़िल्में देखें।',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appLanguageProvider.overrideWith(
              (ref) => AppLanguageNotifier(AppLanguage.id),
            ),
            storyEventBannerProvider.overrideWith(
              (ref) => _TestEventBannerNotifier(mockEvent),
            ),
            cinevaStoryProvider(StoryPeriod.thisYear).overrideWithValue(
              buildRichStoryData(),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: StoryHomeEventBanner()),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Perjalanan Sinema 2026-mu Siap!'), findsOneWidget);

      // Tap dismiss close icon
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Perjalanan Sinema 2026-mu Siap!'), findsNothing);
    });
  });
}
