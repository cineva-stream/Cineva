import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cineva/features/player/data/services/player_av_sync_config.dart';
import 'package:cineva/features/player/presentation/widgets/player_double_tap_feedback_overlay.dart';

void main() {
  group('PlayerAvSyncConfig HLS Stability & Drift Guard Tests', () {
    test('onlineHlsMpvProperties enforces balanced 30s readahead, PTS hygiene, and reconnect flags', () {
      const props = PlayerAvSyncConfig.onlineHlsMpvProperties;

      expect(int.parse(props['demuxer-readahead-secs']!), lessThanOrEqualTo(30));
      expect(int.parse(props['cache-secs']!), lessThanOrEqualTo(30));
      expect(props['cache'], 'yes');
      expect(props['cache-pause'], 'yes');
      expect(props['cache-pause-initial'], 'yes');
      expect(props['initial-audio-sync'], 'yes');
      expect(props['video-sync'], 'audio');
      expect(props['framedrop'], 'vo');
      expect(props['demuxer-lavf-o'], contains('ignore_editlist=1'));
      expect(props['demuxer-lavf-o'], contains('genpts'));
      expect(props['stream-lavf-o'], contains('reconnect=1'));
      expect(props['stream-lavf-o'], contains('reconnect_streamed=1'));
    });

    test('hlsBitrateForQuality maps quality presets to safe pre-open HLS bitrates', () {
      expect(PlayerAvSyncConfig.hlsBitrateForQuality('Auto'), 'max');
      expect(PlayerAvSyncConfig.hlsBitrateForQuality('1080p'), 'max');
      expect(PlayerAvSyncConfig.hlsBitrateForQuality('720p'), '3500000');
      expect(PlayerAvSyncConfig.hlsBitrateForQuality('480p'), '1500000');
      expect(PlayerAvSyncConfig.hlsBitrateForQuality('360p'), '1500000');
    });

    test('shouldTriggerAvDesyncResync detects genuine >=2.5s split and respects guards & cooldown', () {
      final now = DateTime(2026, 12, 14, 9, 0, 0);

      // Genuine HLS video-reset desync (e.g. video at 00:00 while audio at 01:00 -> avsync = 60s)
      expect(
        PlayerAvSyncConfig.shouldTriggerAvDesyncResync(
          avSyncSeconds: 58.4,
          isPlaying: true,
          isBuffering: false,
          isSwitchingQuality: false,
          isSwitchingAudio: false,
          isScrubbing: false,
          position: const Duration(seconds: 60),
          lastResyncAt: null,
          now: now,
        ),
        isTrue,
      );

      // Negative large drift (-3.2s) also triggers
      expect(
        PlayerAvSyncConfig.shouldTriggerAvDesyncResync(
          avSyncSeconds: -3.2,
          isPlaying: true,
          isBuffering: false,
          isSwitchingQuality: false,
          isSwitchingAudio: false,
          isScrubbing: false,
          position: const Duration(seconds: 45),
          lastResyncAt: null,
          now: now,
        ),
        isTrue,
      );

      // Normal tiny jitter (0.15s) -> MUST NOT trigger
      expect(
        PlayerAvSyncConfig.shouldTriggerAvDesyncResync(
          avSyncSeconds: 0.15,
          isPlaying: true,
          isBuffering: false,
          isSwitchingQuality: false,
          isSwitchingAudio: false,
          isScrubbing: false,
          position: const Duration(seconds: 60),
          lastResyncAt: null,
          now: now,
        ),
        isFalse,
      );

      // Within 12s cooldown -> MUST NOT loop
      expect(
        PlayerAvSyncConfig.shouldTriggerAvDesyncResync(
          avSyncSeconds: 12.0,
          isPlaying: true,
          isBuffering: false,
          isSwitchingQuality: false,
          isSwitchingAudio: false,
          isScrubbing: false,
          position: const Duration(seconds: 70),
          lastResyncAt: now.subtract(const Duration(seconds: 5)),
          now: now,
        ),
        isFalse,
      );

      // During startup (<= 3s), buffering, quality switch, or paused -> MUST NOT trigger
      expect(
        PlayerAvSyncConfig.shouldTriggerAvDesyncResync(
          avSyncSeconds: 5.0,
          isPlaying: true,
          isBuffering: false,
          isSwitchingQuality: false,
          isSwitchingAudio: false,
          isScrubbing: false,
          position: const Duration(seconds: 2),
          lastResyncAt: null,
          now: now,
        ),
        isFalse,
      );
      expect(
        PlayerAvSyncConfig.shouldTriggerAvDesyncResync(
          avSyncSeconds: 5.0,
          isPlaying: true,
          isBuffering: true,
          isSwitchingQuality: false,
          isSwitchingAudio: false,
          isScrubbing: false,
          position: const Duration(seconds: 60),
          lastResyncAt: null,
          now: now,
        ),
        isFalse,
      );
      expect(
        PlayerAvSyncConfig.shouldTriggerAvDesyncResync(
          avSyncSeconds: 5.0,
          isPlaying: true,
          isBuffering: false,
          isSwitchingQuality: true,
          isSwitchingAudio: false,
          isScrubbing: false,
          position: const Duration(seconds: 60),
          lastResyncAt: null,
          now: now,
        ),
        isFalse,
      );
    });
  });

  group('Controls-Visible 3-Zone Double-Tap Surface Tests', () {
    testWidgets(
      'Double-tapping Left (-10s), Center (Play/Pause), and Right (+10s) works seamlessly while controls overlay is visible without hiding controls',
      (tester) async {
        tester.view.physicalSize = const Size(900, 450);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        bool showControls = true;
        bool isPlaying = true;
        int positionSec = 120;
        double? lastDx;
        PlayerDoubleTapZone? hudZone;
        int hudSeconds = 0;
        int hudNonce = 0;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              void handleDoubleTap(double width) {
                final zone = resolvePlayerDoubleTapZone(
                  localDx: lastDx ?? (width / 2),
                  totalWidth: width,
                );
                setState(() {
                  hudZone = zone;
                  hudNonce++;
                  if (zone == PlayerDoubleTapZone.left) {
                    positionSec -= 10;
                    hudSeconds = 10;
                  } else if (zone == PlayerDoubleTapZone.right) {
                    positionSec += 10;
                    hudSeconds = 10;
                  } else {
                    isPlaying = !isPlaying;
                    hudSeconds = 0;
                  }
                });
              }

              return MaterialApp(
                home: Scaffold(
                  body: Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: Colors.black),
                      // Mirrors Layer 5 (Controls Overlay with explicit center GestureDetector)
                      IgnorePointer(
                        ignoring: !showControls,
                        child: Column(
                          children: [
                            const SizedBox(height: 56),
                            Expanded(
                              child: GestureDetector(
                                key: const Key(
                                  'player_controls_overlay_gesture_surface',
                                ),
                                behavior: HitTestBehavior.opaque,
                                onTap: () =>
                                    setState(() => showControls = !showControls),
                                onDoubleTapDown: (d) =>
                                    lastDx = d.localPosition.dx,
                                onDoubleTap: () => handleDoubleTap(900),
                                child: const SizedBox.expand(),
                              ),
                            ),
                            const SizedBox(height: 56),
                          ],
                        ),
                      ),
                      // Mirrors Layer 5.1 (HUD Feedback rendered ABOVE Controls)
                      PlayerDoubleTapFeedbackOverlay(
                        activeZone: hudZone,
                        accumulatedSeconds: hudSeconds,
                        isPausedFeedback: !isPlaying,
                        feedbackNonce: hudNonce,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );

        Future<void> doubleTapAt(Offset point) async {
          await tester.tapAt(point);
          await tester.pump(const Duration(milliseconds: 60));
          await tester.tapAt(point);
          await tester.pump(const Duration(milliseconds: 120));
        }

        // 1. Double-tap Left while controls visible -> -10s, controls remain visible, HUD shown on top
        await doubleTapAt(const Offset(120, 225));
        expect(positionSec, 110);
        expect(showControls, isTrue);
        expect(find.byKey(const Key('player_double_tap_left_badge')), findsOneWidget);

        // 2. Double-tap Center while controls visible -> toggles Play/Pause
        await doubleTapAt(const Offset(450, 225));
        expect(isPlaying, isFalse);
        expect(showControls, isTrue);
        expect(find.byKey(const Key('player_double_tap_center_badge')), findsOneWidget);

        // 3. Double-tap Right while controls visible -> +10s
        await doubleTapAt(const Offset(780, 225));
        expect(positionSec, 120);
        expect(showControls, isTrue);
        expect(find.byKey(const Key('player_double_tap_right_badge')), findsOneWidget);

        // 4. Single-tap center -> hides controls after double-tap timeout
        await tester.tapAt(const Offset(450, 225));
        await tester.pump(const Duration(milliseconds: 400));
        expect(showControls, isFalse);
      },
    );
  });
}
