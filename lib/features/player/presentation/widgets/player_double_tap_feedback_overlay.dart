import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../app/theme/app_colors.dart';

/// Horizontal tap zone for Cineva's 3-zone player controls.
enum PlayerDoubleTapZone {
  left,
  center,
  right,
}

/// Resolves a horizontal pointer offset [localDx] within [totalWidth] into
/// three equal thirds:
/// - Left   `[0, 1/3)`   → Rewind 10 seconds
/// - Center `[1/3, 2/3]` → Toggle Play / Pause
/// - Right  `(2/3, 1]`   → Forward 10 seconds
PlayerDoubleTapZone resolvePlayerDoubleTapZone({
  required double localDx,
  required double totalWidth,
}) {
  if (totalWidth <= 0) return PlayerDoubleTapZone.center;
  final fraction = (localDx / totalWidth).clamp(0.0, 1.0);
  if (fraction < 1.0 / 3.0) {
    return PlayerDoubleTapZone.left;
  }
  if (fraction > 2.0 / 3.0) {
    return PlayerDoubleTapZone.right;
  }
  return PlayerDoubleTapZone.center;
}

/// Sleek, non-blocking (`IgnorePointer`) cinema HUD feedback triggered by
/// 3-zone double-taps on Mobile or arrow/space keyboard shortcuts on Windows.
///
/// - Left / Right: Curved translucent arc scrim + 3 cascading animated chevrons
///   + bold tabular accumulated seconds (`-10s`, `-20s` / `+10s`, `+20s`).
/// - Center: Frosted glass circle + expanding Cineva Amber pulse ring + crisp
///   Play / Pause icon.
class PlayerDoubleTapFeedbackOverlay extends StatefulWidget {
  final PlayerDoubleTapZone? activeZone;
  final int accumulatedSeconds;
  final bool isPausedFeedback;
  final int feedbackNonce;

  const PlayerDoubleTapFeedbackOverlay({
    super.key,
    required this.activeZone,
    required this.accumulatedSeconds,
    required this.isPausedFeedback,
    required this.feedbackNonce,
  });

  @override
  State<PlayerDoubleTapFeedbackOverlay> createState() =>
      _PlayerDoubleTapFeedbackOverlayState();
}

class _PlayerDoubleTapFeedbackOverlayState
    extends State<PlayerDoubleTapFeedbackOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 580),
    );
    if (widget.activeZone != null) {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void didUpdateWidget(covariant PlayerDoubleTapFeedbackOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeZone != null &&
        (widget.feedbackNonce != oldWidget.feedbackNonce ||
            widget.activeZone != oldWidget.activeZone)) {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final zone = widget.activeZone;
    if (zone == null) return const SizedBox.shrink();

    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          // Smooth quick rise (0..0.18), steady hold (0.18..0.72), gentle fade (0.72..1.0)
          final double fadeOpacity;
          if (t < 0.16) {
            fadeOpacity = Curves.easeOut.transform(t / 0.16);
          } else if (t < 0.72) {
            fadeOpacity = 1.0;
          } else {
            fadeOpacity = 1.0 - Curves.easeIn.transform((t - 0.72) / 0.28);
          }

          if (zone == PlayerDoubleTapZone.center) {
            return _buildCenterPlayPausePulse(t, fadeOpacity);
          }

          return _buildSideSeekRipple(
            isRight: zone == PlayerDoubleTapZone.right,
            t: t,
            opacity: fadeOpacity,
          );
        },
      ),
    );
  }

  Widget _buildCenterPlayPausePulse(double t, double opacity) {
    final ringScale = 0.85 + (Curves.easeOutCubic.transform(t) * 0.65);
    final ringOpacity = (1.0 - t).clamp(0.0, 1.0) * 0.65;
    final badgeScale = t < 0.22
        ? 0.82 + (Curves.easeOutBack.transform(t / 0.22) * 0.18)
        : 1.0 + ((t - 0.22) * 0.08);

    return Center(
      child: Opacity(
        opacity: opacity.clamp(0.0, 1.0),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Transform.scale(
              scale: ringScale,
              child: Container(
                width: 78,
                height: 78,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: ringOpacity),
                    width: 2.2,
                  ),
                ),
              ),
            ),
            Transform.scale(
              scale: badgeScale,
              child: Container(
                key: const Key('player_double_tap_center_badge'),
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black.withValues(alpha: 0.68),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.7),
                    width: 1.4,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.22),
                      blurRadius: 22,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: Icon(
                  widget.isPausedFeedback
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 38,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSideSeekRipple({
    required bool isRight,
    required double t,
    required double opacity,
  }) {
    final seconds = math.max(10, widget.accumulatedSeconds.abs());
    final label = isRight ? '+${seconds}s' : '-${seconds}s';

    return LayoutBuilder(
      builder: (context, constraints) {
        final arcWidth = math.min(constraints.maxWidth * 0.42, 320.0);
        final arcRadius = math.max(constraints.maxHeight * 0.7, 200.0);

        return Align(
          alignment: isRight ? Alignment.centerRight : Alignment.centerLeft,
          child: Opacity(
            opacity: opacity.clamp(0.0, 1.0),
            child: Container(
              key: Key(
                isRight
                    ? 'player_double_tap_right_badge'
                    : 'player_double_tap_left_badge',
              ),
              width: arcWidth,
              height: constraints.maxHeight,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: isRight ? Alignment.centerRight : Alignment.centerLeft,
                  radius: 1.05,
                  colors: [
                    AppColors.primary.withValues(alpha: 0.22),
                    Colors.black.withValues(alpha: 0.42),
                    Colors.black.withValues(alpha: 0.0),
                  ],
                  stops: const [0.0, 0.62, 1.0],
                ),
                borderRadius: isRight
                    ? BorderRadius.horizontal(left: Radius.circular(arcRadius))
                    : BorderRadius.horizontal(
                        right: Radius.circular(arcRadius),
                      ),
              ),
              child: Center(
                child: Padding(
                  padding: EdgeInsets.only(
                    left: isRight ? 18 : 0,
                    right: isRight ? 0 : 18,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _CascadingSeekChevrons(isRight: isRight, progress: t),
                      const SizedBox(height: 6),
                      Text(
                        label,
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.2,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          shadows: const [
                            Shadow(
                              color: Colors.black87,
                              blurRadius: 10,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CascadingSeekChevrons extends StatelessWidget {
  final bool isRight;
  final double progress;

  const _CascadingSeekChevrons({
    required this.isRight,
    required this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final indices = isRight ? const [0, 1, 2] : const [2, 1, 0];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: indices.map((waveOrder) {
        final phase = ((progress * 1.8) - (waveOrder * 0.24)).clamp(0.0, 1.0);
        final alpha = 0.28 + (math.sin(phase * math.pi) * 0.72);
        return Align(
          widthFactor: 0.62,
          child: Icon(
            isRight
                ? Icons.chevron_right_rounded
                : Icons.chevron_left_rounded,
            size: 32,
            color: Colors.white.withValues(alpha: alpha.clamp(0.25, 1.0)),
          ),
        );
      }).toList(),
    );
  }
}
