import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cineva/core/localization/app_language.dart';
import 'package:cineva/core/localization/app_strings.dart';
import 'package:cineva/features/player/presentation/widgets/player_double_tap_feedback_overlay.dart';
import 'package:cineva/features/player/presentation/widgets/player_gesture_tutorial_overlay.dart';

void main() {
  group('3-Zone Double-Tap Zone Resolver & HUD Feedback Tests', () {
    test('resolvePlayerDoubleTapZone divides any width into exact 1/3 left, center, right zones', () {
      const width = 900.0;
      expect(
        resolvePlayerDoubleTapZone(localDx: 0, totalWidth: width),
        PlayerDoubleTapZone.left,
      );
      expect(
        resolvePlayerDoubleTapZone(localDx: 299.0, totalWidth: width),
        PlayerDoubleTapZone.left,
      );
      expect(
        resolvePlayerDoubleTapZone(localDx: 300.0, totalWidth: width),
        PlayerDoubleTapZone.center,
      );
      expect(
        resolvePlayerDoubleTapZone(localDx: 450.0, totalWidth: width),
        PlayerDoubleTapZone.center,
      );
      expect(
        resolvePlayerDoubleTapZone(localDx: 600.0, totalWidth: width),
        PlayerDoubleTapZone.center,
      );
      expect(
        resolvePlayerDoubleTapZone(localDx: 601.0, totalWidth: width),
        PlayerDoubleTapZone.right,
      );
      expect(
        resolvePlayerDoubleTapZone(localDx: 900.0, totalWidth: width),
        PlayerDoubleTapZone.right,
      );
      expect(
        resolvePlayerDoubleTapZone(localDx: 100.0, totalWidth: 0),
        PlayerDoubleTapZone.center,
      );
    });

    testWidgets(
      'PlayerDoubleTapFeedbackOverlay renders left -20s, center Play/Pause, and right +10s HUD cleanly',
      (tester) async {
        Future<void> pumpHud({
          required PlayerDoubleTapZone zone,
          int secs = 10,
          bool isPaused = false,
          int nonce = 1,
        }) async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 800,
                  height: 400,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      PlayerDoubleTapFeedbackOverlay(
                        activeZone: zone,
                        accumulatedSeconds: secs,
                        isPausedFeedback: isPaused,
                        feedbackNonce: nonce,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 120));
        }

        // Left -20s accumulated rewind
        await pumpHud(zone: PlayerDoubleTapZone.left, secs: 20, nonce: 1);
        expect(find.byKey(const Key('player_double_tap_left_badge')), findsOneWidget);
        expect(find.text('-20s'), findsOneWidget);

        // Center Pause pulse
        await pumpHud(zone: PlayerDoubleTapZone.center, isPaused: true, nonce: 2);
        expect(find.byKey(const Key('player_double_tap_center_badge')), findsOneWidget);
        expect(find.byIcon(Icons.pause_rounded), findsOneWidget);

        // Right +10s forward
        await pumpHud(zone: PlayerDoubleTapZone.right, secs: 10, nonce: 3);
        expect(find.byKey(const Key('player_double_tap_right_badge')), findsOneWidget);
        expect(find.text('+10s'), findsOneWidget);
      },
    );
  });

  group('PlayerGestureTutorialOverlay 3-Language Mobile & Desktop Live Tutorial Tests', () {
    test('All live tutorial strings are localized in ID, EN, and HI', () {
      for (final lang in AppLanguage.values) {
        final s = AppStrings(lang);
        expect(s.playerGestureTutorialBadge, isNotEmpty);
        expect(s.playerGestureStep1Title, isNotEmpty);
        expect(s.playerGestureStep2Title, isNotEmpty);
        expect(s.playerGestureStep3Title, isNotEmpty);
        expect(s.playerDesktopStep1Title, isNotEmpty);
        expect(s.playerDesktopStep2Title, isNotEmpty);
        expect(s.playerDesktopStep3Title, isNotEmpty);
        expect(s.playerGestureUnderstandCheckbox, isNotEmpty);
        expect(s.playerGestureNext, isNotEmpty);
        expect(s.playerGestureSkip, isNotEmpty);
      }

      expect(
        const AppStrings(AppLanguage.id).playerGestureUnderstandCheckbox,
        'Aku mengerti',
      );
      expect(
        const AppStrings(AppLanguage.en).playerGestureUnderstandCheckbox,
        'I understand',
      );
      expect(
        const AppStrings(AppLanguage.hi).playerGestureUnderstandCheckbox,
        'मैं समझ गया',
      );
    });

    testWidgets(
      'Mobile tutorial walks through 3 double-tap zones, renders without overflow on compact landscape (640x360), and only persists when "Aku mengerti" is checked',
      (tester) async {
        tester.view.physicalSize = const Size(640, 360);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        bool? resultDoNotShowAgain;
        const s = AppStrings(AppLanguage.id);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PlayerGestureTutorialOverlay(
                strings: s,
                isDesktopMode: false,
                onComplete: (doNotShowAgain) {
                  resultDoNotShowAgain = doNotShowAgain;
                },
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));

        // Step 1: Left double-tap (-10s) -> checkbox MUST NOT appear
        expect(find.text(s.playerGestureStep1Title), findsOneWidget);
        expect(
          find.byKey(const Key('player_tutorial_understand_checkbox')),
          findsNothing,
        );

        // Advance to Step 2 via Next -> checkbox MUST STILL NOT appear
        await tester.tap(find.byKey(const Key('player_tutorial_next_btn')));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text(s.playerGestureStep2Title), findsOneWidget);
        expect(
          find.byKey(const Key('player_tutorial_understand_checkbox')),
          findsNothing,
        );

        // Advance to Step 3 via Next -> checkbox MUST appear ONLY here
        await tester.tap(find.byKey(const Key('player_tutorial_next_btn')));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text(s.playerGestureStep3Title), findsOneWidget);

        // Step 3 MUST show "Aku mengerti" checkbox + Next button
        final checkboxFinder =
            find.byKey(const Key('player_tutorial_understand_checkbox'));
        expect(checkboxFinder, findsOneWidget);
        expect(find.text('Aku mengerti'), findsOneWidget);

        // Check "Aku mengerti" and tap Next -> onComplete(true)
        await tester.tap(checkboxFinder);
        await tester.pump(const Duration(milliseconds: 120));
        await tester.tap(find.byKey(const Key('player_tutorial_next_btn')));
        await tester.pump();

        expect(resultDoNotShowAgain, isTrue);
      },
    );

    testWidgets(
      'Leaving "I understand" unchecked on Step 3 completes with doNotShowAgain=false so tutorial shows again next time',
      (tester) async {
        tester.view.physicalSize = const Size(844, 390);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        bool? resultDoNotShowAgain;
        const s = AppStrings(AppLanguage.en);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PlayerGestureTutorialOverlay(
                strings: s,
                isDesktopMode: false,
                onComplete: (doNotShowAgain) {
                  resultDoNotShowAgain = doNotShowAgain;
                },
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // Next -> Step 2 -> Next -> Step 3 -> Next WITHOUT checking checkbox
        await tester.tap(find.byKey(const Key('player_tutorial_next_btn')));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.byKey(const Key('player_tutorial_next_btn')));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('I understand'), findsOneWidget);

        await tester.tap(find.byKey(const Key('player_tutorial_next_btn')));
        await tester.pump();

        expect(resultDoNotShowAgain, isFalse);
      },
    );

    testWidgets(
      'Windows/Desktop mode shows keyboard keycap instructions (Left Arrow, Space, Right Arrow) in Hindi without touch icon and responds to real key presses',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        bool? resultDoNotShowAgain;
        const s = AppStrings(AppLanguage.hi);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PlayerGestureTutorialOverlay(
                strings: s,
                isDesktopMode: true,
                onComplete: (doNotShowAgain) {
                  resultDoNotShowAgain = doNotShowAgain;
                },
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));

        // Step 1: Left Arrow keycap (NO touch_app icon!)
        expect(find.text(s.playerDesktopStep1Title), findsOneWidget);
        expect(find.byKey(const Key('player_tutorial_keycap_0')), findsOneWidget);
        expect(find.byIcon(Icons.touch_app_rounded), findsNothing);

        // Live test: press real Left Arrow key -> triggers success badge & advances to Step 2!
        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text(s.playerGestureNiceFeedback), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 750));
        await tester.pump(const Duration(milliseconds: 350));

        // Step 2: Spacebar keycap
        expect(find.text(s.playerDesktopStep2Title), findsOneWidget);
        expect(find.text('SPACE'), findsOneWidget);

        // Live test: press real Space key -> advances to Step 3!
        await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pump(const Duration(milliseconds: 350));

        // Step 3: Right Arrow keycap + Hindi "मैं समझ गया" checkbox
        expect(find.text(s.playerDesktopStep3Title), findsOneWidget);
        expect(find.text('मैं समझ गया'), findsOneWidget);

        // Check checkbox & tap Next
        await tester.tap(
          find.byKey(const Key('player_tutorial_understand_checkbox')),
        );
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.byKey(const Key('player_tutorial_next_btn')));
        await tester.pump();

        expect(resultDoNotShowAgain, isTrue);
      },
    );
  });
}
