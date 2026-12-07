import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cineva/features/player/presentation/widgets/timeline_mini_preview_bubble.dart';

void main() {
  group('TimelineMiniPreviewBubble Unit Tests', () {
    test('formatTimestamp correctly formats duration with and without hours', () {
      // With hours
      expect(
        TimelineMiniPreviewBubble.formatTimestamp(
          const Duration(hours: 1, minutes: 24, seconds: 15),
        ),
        '01:24:15',
      );
      expect(
        TimelineMiniPreviewBubble.formatTimestamp(
          const Duration(hours: 2, minutes: 5, seconds: 9),
        ),
        '02:05:09',
      );

      // Without hours (< 1 hour)
      expect(
        TimelineMiniPreviewBubble.formatTimestamp(
          const Duration(minutes: 15, seconds: 30),
        ),
        '15:30',
      );
      expect(
        TimelineMiniPreviewBubble.formatTimestamp(
          const Duration(seconds: 45),
        ),
        '00:45',
      );

      // Forced hours (< 1 hour but forceHours is true)
      expect(
        TimelineMiniPreviewBubble.formatTimestamp(
          const Duration(minutes: 15, seconds: 30),
          forceHours: true,
        ),
        '00:15:30',
      );
    });

    test('formatDelta correctly formats forward and backward seek differences', () {
      const current = Duration(minutes: 10);

      // Forward seek (+05:30)
      const targetForward = Duration(minutes: 15, seconds: 30);
      expect(
        TimelineMiniPreviewBubble.formatDelta(targetForward, current),
        '+05:30',
      );

      // Forward seek across hour (+01:05:00)
      const targetForwardHour = Duration(hours: 1, minutes: 15);
      expect(
        TimelineMiniPreviewBubble.formatDelta(targetForwardHour, current),
        '+01:05:00',
      );

      // Backward seek (-02:15)
      const targetBackward = Duration(minutes: 7, seconds: 45);
      expect(
        TimelineMiniPreviewBubble.formatDelta(targetBackward, current),
        '-02:15',
      );

      // Negligible difference (< 1 second)
      const targetSame = Duration(minutes: 10, milliseconds: 300);
      expect(
        TimelineMiniPreviewBubble.formatDelta(targetSame, current),
        '00:00',
      );
    });
  });

  group('TimelineMiniPreviewBubble Minimalist Presentation Tests', () {
    testWidgets(
      'Renders ONLY clean 16:9 preview frame and seeked timestamp directly below it (no title, delta pill, or beak clutter)',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Stack(
                clipBehavior: Clip.none,
                children: [
                  TimelineMiniPreviewBubble(
                    targetTime: Duration(hours: 1, minutes: 15, seconds: 45),
                    currentTime: Duration(hours: 1, minutes: 10, seconds: 15),
                    totalDuration: Duration(hours: 2, minutes: 30),
                    title: 'Avengers: Endgame',
                    pointerPositionX: 250,
                    trackWidth: 600,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final frameFinder = find.byKey(const Key('timeline_preview_frame'));
        final timestampFinder =
            find.byKey(const Key('timeline_preview_timestamp'));

        expect(frameFinder, findsOneWidget);
        expect(timestampFinder, findsOneWidget);
        expect(find.text('01:15:45'), findsOneWidget);

        // Verify timestamp is positioned strictly BELOW the 16:9 preview frame
        final frameRect = tester.getRect(frameFinder);
        final timeRect = tester.getRect(timestampFinder);
        expect(frameRect.width, TimelineMiniPreviewBubble.bubbleWidth);
        expect(frameRect.height, TimelineMiniPreviewBubble.bubbleHeight);
        expect(timeRect.top, greaterThanOrEqualTo(frameRect.bottom));

        // Verify minimalist clean UI: NO title overlay, NO delta pill, NO icons
        expect(find.text('Avengers: Endgame'), findsNothing);
        expect(find.text('+05:30'), findsNothing);
        expect(find.byIcon(Icons.fast_forward_rounded), findsNothing);
        expect(find.byIcon(Icons.fast_rewind_rounded), findsNothing);
      },
    );

    testWidgets(
      'Displays backward seek timestamp cleanly below preview image without rewind pill clutter',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Stack(
                clipBehavior: Clip.none,
                children: [
                  TimelineMiniPreviewBubble(
                    targetTime: Duration(minutes: 5, seconds: 30),
                    currentTime: Duration(minutes: 8, seconds: 0),
                    totalDuration: Duration(minutes: 45),
                    title: 'Breaking Bad S01:E01',
                    pointerPositionX: 100,
                    trackWidth: 500,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('05:30'), findsOneWidget);
        expect(find.text('-02:30'), findsNothing);
        expect(find.byIcon(Icons.fast_rewind_rounded), findsNothing);
        expect(find.text('Breaking Bad S01:E01'), findsNothing);
      },
    );

    testWidgets('Clamps horizontally at left boundary (pointerPositionX = 0)', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              clipBehavior: Clip.none,
              children: [
                TimelineMiniPreviewBubble(
                  targetTime: Duration(seconds: 0),
                  currentTime: Duration(minutes: 5),
                  totalDuration: Duration(minutes: 20),
                  pointerPositionX: 0,
                  trackWidth: 400,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final positionedFinder = find.byWidgetPredicate(
        (w) => w is Positioned && w.bottom == 24.0,
      );
      expect(positionedFinder, findsOneWidget);
      final positioned = tester.widget<Positioned>(positionedFinder);
      expect(positioned.left, 0.0);
    });

    testWidgets(
      'Clamps horizontally at right boundary (pointerPositionX = trackWidth)',
      (tester) async {
        const trackWidth = 500.0;
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Stack(
                clipBehavior: Clip.none,
                children: [
                  TimelineMiniPreviewBubble(
                    targetTime: Duration(minutes: 50),
                    currentTime: Duration(minutes: 10),
                    totalDuration: Duration(minutes: 50),
                    pointerPositionX: trackWidth,
                    trackWidth: trackWidth,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final positionedFinder = find.byWidgetPredicate(
          (w) => w is Positioned && w.bottom == 24.0,
        );
        expect(positionedFinder, findsOneWidget);
        final positioned = tester.widget<Positioned>(positionedFinder);
        expect(
          positioned.left,
          trackWidth - TimelineMiniPreviewBubble.bubbleWidth,
        );
      },
    );
  });
}
