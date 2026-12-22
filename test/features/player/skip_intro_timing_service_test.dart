import 'package:cineva/core/localization/app_language.dart';
import 'package:cineva/core/localization/app_strings.dart';
import 'package:cineva/features/player/data/services/skip_intro_timing_service.dart';
import 'package:cineva/features/player/domain/models/skip_intro_timing.dart';
import 'package:cineva/features/player/presentation/widgets/skip_intro_floating_pill.dart';
import 'package:cineva/features/player/presentation/widgets/skip_intro_timing_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SkipIntroTimingService.evaluate', () {
    test('stays hidden when setting toggle is OFF (default)', () {
      final eval = SkipIntroTimingService.evaluate(
        enabled: false,
        position: const Duration(seconds: 15),
        duration: const Duration(minutes: 45),
        dismissedForCurrentItem: false,
      );
      expect(eval.visible, isFalse);
    });

    test('defaults to +1 minute jump when enabled and no Supabase data exists', () {
      final eval = SkipIntroTimingService.evaluate(
        enabled: true,
        position: const Duration(seconds: 25),
        duration: const Duration(minutes: 100),
        dismissedForCurrentItem: false,
      );
      expect(eval.visible, isTrue);
      expect(eval.isCommunity, isFalse);
      expect(eval.targetPosition, const Duration(seconds: 85));

      final pastWindow = SkipIntroTimingService.evaluate(
        enabled: true,
        position: const Duration(minutes: 3, seconds: 5),
        duration: const Duration(minutes: 100),
        dismissedForCurrentItem: false,
      );
      expect(pastWindow.visible, isFalse);
    });

    test('supports end-only community mark (03:12 -> jumps straight to 03:12)', () {
      const endOnly = SkipIntroTiming(
        mediaType: 'movie',
        tmdbId: 550,
        introStartSeconds: 0,
        introEndSeconds: 192, // 03:12
      );

      final early = SkipIntroTimingService.evaluate(
        enabled: true,
        position: const Duration(seconds: 5),
        duration: const Duration(minutes: 120),
        communityTiming: endOnly,
        dismissedForCurrentItem: false,
      );
      expect(early.visible, isTrue);
      expect(early.isCommunity, isTrue);
      expect(early.targetPosition, const Duration(minutes: 3, seconds: 12));

      final afterEnd = SkipIntroTimingService.evaluate(
        enabled: true,
        position: const Duration(minutes: 3, seconds: 15),
        duration: const Duration(minutes: 120),
        communityTiming: endOnly,
        dismissedForCurrentItem: false,
      );
      expect(afterEnd.visible, isFalse);
    });

    test('supports start-to-end community range for TV shows with cold open', () {
      const range = SkipIntroTiming(
        mediaType: 'tv',
        tmdbId: 1399,
        seasonNumber: 1,
        introStartSeconds: 90, // 01:30
        introEndSeconds: 185, // 03:05
      );

      final beforeColdOpenEnds = SkipIntroTimingService.evaluate(
        enabled: true,
        position: const Duration(seconds: 40),
        duration: const Duration(minutes: 50),
        communityTiming: range,
        dismissedForCurrentItem: false,
      );
      expect(beforeColdOpenEnds.visible, isFalse);

      final duringIntro = SkipIntroTimingService.evaluate(
        enabled: true,
        position: const Duration(minutes: 1, seconds: 45),
        duration: const Duration(minutes: 50),
        communityTiming: range,
        dismissedForCurrentItem: false,
      );
      expect(duringIntro.visible, isTrue);
      expect(duringIntro.targetPosition, const Duration(minutes: 3, seconds: 5));
    });
  });

  testWidgets('SkipIntroFloatingPill shows exact target and triggers callbacks', (tester) async {
    var skipped = false;
    var dismissed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SkipIntroFloatingPill(
            evaluation: const SkipIntroEvaluation(
              visible: true,
              targetPosition: Duration(minutes: 3, seconds: 12),
              isCommunity: true,
            ),
            s: const AppStrings(AppLanguage.id),
            onSkip: () => skipped = true,
            onDismiss: () => dismissed = true,
          ),
        ),
      ),
    );

    expect(find.text('Lewati Intro · 03:12'), findsOneWidget);
    await tester.tap(find.byKey(const Key('skip_intro_action_btn')));
    expect(skipped, isTrue);

    await tester.tap(find.byKey(const Key('skip_intro_dismiss_btn')));
    expect(dismissed, isTrue);
  });

  testWidgets('SkipIntroTimingPanel 1-tap Mark End Only at 03:12 submits start=0 end=192', (tester) async {
    SkipIntroTiming? submitted;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: const Color(0xFF0C0C0D),
          body: SizedBox(
            width: 340,
            child: SkipIntroTimingPanel(
              mediaType: 'movie',
              tmdbId: 550,
              title: 'Fight Club',
              currentPosition: const Duration(minutes: 3, seconds: 12),
              totalDuration: const Duration(minutes: 139),
              s: const AppStrings(AppLanguage.id),
              onSubmitted: (t) => submitted = t,
              onSkip: () {},
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('skip_intro_mark_end_btn')), findsOneWidget);
    await tester.tap(find.byKey(const Key('skip_intro_mark_end_btn')));
    await tester.pump();

    await tester.tap(find.byKey(const Key('skip_intro_submit_btn')));
    await tester.pumpAndSettle();

    expect(submitted, isNotNull);
    expect(submitted!.mediaType, 'movie');
    expect(submitted!.introStartSeconds, 0);
    expect(submitted!.introEndSeconds, 192);
    expect(submitted!.isEndOnly, isTrue);
  });
}
