import 'package:cineva/core/localization/app_language.dart';
import 'package:cineva/core/localization/app_strings.dart';
import 'package:cineva/features/player/data/services/next_episode_timing_service.dart';
import 'package:cineva/features/player/domain/models/next_episode_timing.dart';
import 'package:cineva/features/player/presentation/widgets/next_episode_timing_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('NextEpisodeTimingService', () {
    test('uses 45 seconds as default lead window and clamps community timings', () {
      expect(NextEpisodeTimingService.defaultLeadSeconds, 45);
      expect(NextEpisodeTimingService.resolveEffectiveLeadSeconds(null), 45);
      expect(
        NextEpisodeTimingService.resolveEffectiveLeadSeconds(
          const NextEpisodeTiming(tmdbId: 100, secondsBeforeEnd: 90),
        ),
        90,
      );
      expect(
        NextEpisodeTimingService.resolveEffectiveLeadSeconds(
          const NextEpisodeTiming(tmdbId: 100, secondsBeforeEnd: 5),
        ),
        10,
      );
    });

    test('builds headers correctly for new sb_publishable_ keys vs legacy JWT anon keys', () {
      final pubHeaders = NextEpisodeTimingService.buildSupabaseHeaders(
        'sb_publishable_abc123xyz',
      );
      expect(pubHeaders['apikey'], 'sb_publishable_abc123xyz');
      expect(pubHeaders.containsKey('Authorization'), isFalse);

      final legacyHeaders = NextEpisodeTimingService.buildSupabaseHeaders(
        'eyJhbGciOiJIUzI1NiJ9.payload.sig',
      );
      expect(legacyHeaders['apikey'], 'eyJhbGciOiJIUzI1NiJ9.payload.sig');
      expect(
        legacyHeaders['Authorization'],
        'Bearer eyJhbGciOiJIUzI1NiJ9.payload.sig',
      );
    });

    test('selectBestTiming prefers exact season over series-wide default', () {
      final rows = [
        const NextEpisodeTiming(tmdbId: 50, seasonNumber: 0, secondsBeforeEnd: 60),
        const NextEpisodeTiming(tmdbId: 50, seasonNumber: 2, secondsBeforeEnd: 95),
      ];

      expect(
        NextEpisodeTimingService.selectBestTiming(rows, season: 2)?.secondsBeforeEnd,
        95,
      );
      expect(
        NextEpisodeTimingService.selectBestTiming(rows, season: 1)?.secondsBeforeEnd,
        60,
      );
    });

    test('computeSecondsBeforeEnd enforces 10..300s bounds', () {
      expect(
        NextEpisodeTimingService.computeSecondsBeforeEnd(
          position: const Duration(minutes: 40, seconds: 45),
          duration: const Duration(minutes: 42),
        ),
        75,
      );
      expect(
        NextEpisodeTimingService.computeSecondsBeforeEnd(
          position: const Duration(minutes: 41, seconds: 55),
          duration: const Duration(minutes: 42),
        ),
        isNull,
      );
      expect(
        NextEpisodeTimingService.computeSecondsBeforeEnd(
          position: const Duration(minutes: 10),
          duration: const Duration(minutes: 42),
        ),
        isNull,
      );
    });

    test('shouldPromptForSeries never prompts when Supabase already has data or already prompted', () {
      expect(
        NextEpisodeTimingService.shouldPromptForSeries(
          tmdbId: 100,
          hasCommunityTiming: true,
          configuredOverride: true,
          promptedIdsOverride: const {},
        ),
        isFalse,
      );
      expect(
        NextEpisodeTimingService.shouldPromptForSeries(
          tmdbId: 100,
          hasCommunityTiming: false,
          configuredOverride: true,
          promptedIdsOverride: const {100},
        ),
        isFalse,
      );
      expect(
        NextEpisodeTimingService.shouldPromptForSeries(
          tmdbId: 100,
          hasCommunityTiming: false,
          configuredOverride: true,
          promptedIdsOverride: const {},
        ),
        isTrue,
      );
    });
  });

  testWidgets('NextEpisodeTimingPanel allows 1-tap Mark Current Position and submits', (tester) async {
    NextEpisodeTiming? submitted;
    var skipped = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: const Color(0xFF0C0C0D),
          body: SizedBox(
            width: 340,
            child: NextEpisodeTimingPanel(
              tmdbId: 999,
              season: 1,
              episode: 4,
              seriesTitle: 'Severance',
              currentPosition: const Duration(minutes: 40, seconds: 30),
              totalDuration: const Duration(minutes: 42),
              s: const AppStrings(AppLanguage.id),
              onSubmitted: (t) => submitted = t,
              onSkip: () => skipped = true,
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('next_ep_mark_now_btn')), findsOneWidget);
    await tester.tap(find.byKey(const Key('next_ep_mark_now_btn')));
    await tester.pump();

    await tester.tap(find.byKey(const Key('next_ep_submit_btn')));
    await tester.pumpAndSettle();

    expect(submitted, isNotNull);
    expect(submitted!.tmdbId, 999);
    expect(submitted!.secondsBeforeEnd, 90);
    expect(submitted!.seasonNumber, 0);

    await tester.tap(find.byKey(const Key('next_ep_skip_btn')));
    expect(skipped, isTrue);
  });
}
