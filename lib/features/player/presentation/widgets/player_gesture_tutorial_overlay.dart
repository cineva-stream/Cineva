import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/localization/app_strings.dart';
import 'player_double_tap_feedback_overlay.dart';

/// Minimalist, animated 3-step live interactive tutorial overlay for `PlayerScreen`.
///
/// - **Mobile / Touch (`isDesktopMode == false`)**:
///   Highlights Left (`-10s`), Center (`Play / Pause`), and Right (`+10s`) with a
///   soft gliding spotlight and clean double-tap ripple hint.
/// - **Windows / Desktop (`isDesktopMode == true`)**:
///   Replaces touch pointer icons with crisp minimal keyboard keycaps (`←`, `SPACE`, `→`)
///   and responds live to keyboard presses.
/// - **Final Step Only (`_stepIndex == 2`)**:
///   Shows the minimalist `"Aku mengerti"` / `"I understand"` / `"मैं समझ गया"` checkbox
///   next to the `"Lanjut"` / `"Next"` button. `onComplete(true)` is invoked ONLY when
///   that checkbox is checked before pressing Next.
class PlayerGestureTutorialOverlay extends StatefulWidget {
  final AppStrings strings;
  final bool isDesktopMode;

  /// `doNotShowAgain` is `true` ONLY when the user checked `"Aku mengerti"` on
  /// the final step (Step 3) and pressed Next.
  final ValueChanged<bool> onComplete;

  const PlayerGestureTutorialOverlay({
    super.key,
    required this.strings,
    required this.isDesktopMode,
    required this.onComplete,
  });

  @override
  State<PlayerGestureTutorialOverlay> createState() =>
      _PlayerGestureTutorialOverlayState();
}

class _PlayerGestureTutorialOverlayState
    extends State<PlayerGestureTutorialOverlay>
    with SingleTickerProviderStateMixin {
  int _stepIndex = 0; // Always starts on Step 1 (0 = Left, 1 = Center, 2 = Right)
  bool _understandChecked = false;
  bool _stepPracticedSuccess = false;
  Timer? _autoAdvanceTimer;
  late final AnimationController _hintController;
  final FocusNode _keyboardFocusNode = FocusNode(
    debugLabel: 'PlayerGestureTutorialKeyboardFocus',
  );

  bool get _isFinalStep => _stepIndex == 2;

  @override
  void initState() {
    super.initState();
    _stepIndex = 0;
    _understandChecked = false;
    _hintController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1850),
    )..repeat();
  }

  @override
  void dispose() {
    _autoAdvanceTimer?.cancel();
    _hintController.dispose();
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  PlayerDoubleTapZone get _activeZone {
    switch (_stepIndex) {
      case 0:
        return PlayerDoubleTapZone.left;
      case 1:
        return PlayerDoubleTapZone.center;
      default:
        return PlayerDoubleTapZone.right;
    }
  }

  void _goToStep(int nextIndex) {
    _autoAdvanceTimer?.cancel();
    setState(() {
      _stepIndex = nextIndex.clamp(0, 2);
      _stepPracticedSuccess = false;
      if (_stepIndex < 2) {
        _understandChecked = false;
      }
    });
    _hintController.forward(from: 0.0);
    _hintController.repeat();
  }

  void _handleNextButton() {
    _autoAdvanceTimer?.cancel();
    if (!_isFinalStep) {
      _goToStep(_stepIndex + 1);
    } else {
      widget.onComplete(_understandChecked);
    }
  }

  void _handleSkip() {
    _autoAdvanceTimer?.cancel();
    widget.onComplete(false);
  }

  void _handleLivePracticeSuccess() {
    if (_stepPracticedSuccess) return;
    setState(() => _stepPracticedSuccess = true);
    _autoAdvanceTimer?.cancel();
    // Auto-advance smoothly on Step 1 & Step 2.
    // On Step 3 (final step), keep open so user can toggle "Aku mengerti" & tap Next.
    if (!_isFinalStep) {
      _autoAdvanceTimer = Timer(const Duration(milliseconds: 620), () {
        if (mounted) {
          _goToStep(_stepIndex + 1);
        }
      });
    }
  }

  KeyEventResult _handleDesktopKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape) {
      _handleSkip();
      return KeyEventResult.handled;
    }

    if (widget.isDesktopMode) {
      if (_stepIndex == 0 && key == LogicalKeyboardKey.arrowLeft) {
        _handleLivePracticeSuccess();
        return KeyEventResult.handled;
      }
      if (_stepIndex == 1 && key == LogicalKeyboardKey.space) {
        _handleLivePracticeSuccess();
        return KeyEventResult.handled;
      }
      if (_stepIndex == 2 && key == LogicalKeyboardKey.arrowRight) {
        _handleLivePracticeSuccess();
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  String _stepTitle(AppStrings s) {
    if (widget.isDesktopMode) {
      switch (_stepIndex) {
        case 0:
          return s.playerDesktopStep1Title;
        case 1:
          return s.playerDesktopStep2Title;
        default:
          return s.playerDesktopStep3Title;
      }
    }
    switch (_stepIndex) {
      case 0:
        return s.playerGestureStep1Title;
      case 1:
        return s.playerGestureStep2Title;
      default:
        return s.playerGestureStep3Title;
    }
  }

  String _stepDesc(AppStrings s) {
    if (widget.isDesktopMode) {
      switch (_stepIndex) {
        case 0:
          return s.playerDesktopStep1Desc;
        case 1:
          return s.playerDesktopStep2Desc;
        default:
          return s.playerDesktopStep3Desc;
      }
    }
    switch (_stepIndex) {
      case 0:
        return s.playerGestureStep1Desc;
      case 1:
        return s.playerGestureStep2Desc;
      default:
        return s.playerGestureStep3Desc;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;

    return Focus(
      focusNode: _keyboardFocusNode,
      autofocus: true,
      onKeyEvent: _handleDesktopKeyEvent,
      child: Material(
        color: Colors.transparent,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxHeight < 420;
            final zoneWidth = constraints.maxWidth / 3.0;
            final spotlightLeft = _stepIndex * zoneWidth;

            return Stack(
              fit: StackFit.expand,
              children: [
                // ── 1. Clean Minimalist Dark Scrim ──
                Positioned.fill(
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.78),
                  ),
                ),

                // ── 2. Soft Gliding Active Zone Spotlight + Visual Hint ──
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 360),
                  curve: Curves.easeOutCubic,
                  left: spotlightLeft,
                  top: 0,
                  bottom: 0,
                  width: zoneWidth,
                  child: GestureDetector(
                    key: Key('player_tutorial_active_zone_$_stepIndex'),
                    behavior: HitTestBehavior.opaque,
                    onDoubleTap: widget.isDesktopMode
                        ? null
                        : _handleLivePracticeSuccess,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(0, -0.28),
                          radius: 0.85,
                          colors: [
                            (_stepPracticedSuccess
                                    ? const Color(0xFF22C55E)
                                    : AppColors.primary)
                                .withValues(alpha: 0.16),
                            Colors.transparent,
                          ],
                          stops: const [0.0, 1.0],
                        ),
                      ),
                      child: Align(
                        alignment: Alignment(0, isCompact ? -0.45 : -0.32),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 240),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeIn,
                          child: _stepPracticedSuccess
                              ? _buildMinimalSuccessIcon(s)
                              : (widget.isDesktopMode
                                    ? _buildMinimalDesktopKeycap(
                                        compact: isCompact,
                                      )
                                    : _buildMinimalMobilePulse(
                                        compact: isCompact,
                                      )),
                        ),
                      ),
                    ),
                  ),
                ),

                // ── 3. Minimal Top-Right Skip Action Only ──
                Positioned(
                  top: 0,
                  right: 0,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: isCompact ? 6 : 12,
                      ),
                      child: TextButton(
                        key: const Key('player_tutorial_skip_btn'),
                        onPressed: _handleSkip,
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white60,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                        ),
                        child: Text(
                          s.playerGestureSkip,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // ── 4. Minimalist Bottom Centered Typography & Controls (No Heavy Card Box) ──
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: 0,
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: EdgeInsets.only(bottom: isCompact ? 14 : 26),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 460),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 260),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                transitionBuilder: (child, anim) {
                                  final slide = Tween<Offset>(
                                    begin: const Offset(0.0, 0.08),
                                    end: Offset.zero,
                                  ).animate(anim);
                                  return FadeTransition(
                                    opacity: anim,
                                    child: SlideTransition(
                                      position: slide,
                                      child: child,
                                    ),
                                  );
                                },
                                child: Column(
                                  key: ValueKey<int>(_stepIndex),
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _stepTitle(s),
                                      textAlign: TextAlign.center,
                                      style: GoogleFonts.plusJakartaSans(
                                        color: Colors.white,
                                        fontSize: isCompact ? 15 : 17,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                    SizedBox(height: isCompact ? 4 : 6),
                                    Text(
                                      _stepDesc(s),
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(
                                        color: Colors.white70,
                                        fontSize: isCompact ? 12 : 13,
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              SizedBox(height: isCompact ? 12 : 16),

                              // Minimal Footer Controls:
                              // - Step 1 & Step 2: ONLY dots + Next button (NO checkbox)
                              // - Step 3 (final step ONLY): "Aku mengerti" checkbox + Next button
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (_isFinalStep)
                                    InkWell(
                                      key: const Key(
                                        'player_tutorial_understand_checkbox',
                                      ),
                                      onTap: () => setState(
                                        () => _understandChecked =
                                            !_understandChecked,
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 6,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            AnimatedContainer(
                                              duration: const Duration(
                                                milliseconds: 160,
                                              ),
                                              width: 18,
                                              height: 18,
                                              decoration: BoxDecoration(
                                                color: _understandChecked
                                                    ? AppColors.primary
                                                    : Colors.transparent,
                                                borderRadius:
                                                    BorderRadius.circular(5),
                                                border: Border.all(
                                                  color: _understandChecked
                                                      ? AppColors.primary
                                                      : Colors.white54,
                                                  width: 1.5,
                                                ),
                                              ),
                                              child: _understandChecked
                                                  ? const Icon(
                                                      Icons.check_rounded,
                                                      size: 13,
                                                      color: Colors.black,
                                                    )
                                                  : null,
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              s.playerGestureUnderstandCheckbox,
                                              style:
                                                  GoogleFonts.plusJakartaSans(
                                                color: Colors.white,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                  else
                                    _buildMinimalStepDots(),

                                  const SizedBox(width: 18),

                                  TextButton(
                                    key: const Key('player_tutorial_next_btn'),
                                    onPressed: _handleNextButton,
                                    style: TextButton.styleFrom(
                                      backgroundColor: AppColors.primary,
                                      foregroundColor: Colors.black,
                                      padding: EdgeInsets.symmetric(
                                        horizontal: isCompact ? 18 : 22,
                                        vertical: isCompact ? 8 : 10,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                    ),
                                    child: Text(
                                      s.playerGestureNext,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildMinimalStepDots() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (i) {
        final active = i == _stepIndex;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          margin: const EdgeInsets.symmetric(horizontal: 3),
          width: active ? 18 : 6,
          height: 6,
          decoration: BoxDecoration(
            color: active
                ? AppColors.primary
                : Colors.white.withValues(alpha: 0.28),
            borderRadius: BorderRadius.circular(3),
          ),
        );
      }),
    );
  }

  Widget _buildMinimalSuccessIcon(AppStrings s) {
    return Column(
      key: const ValueKey<String>('tutorial_step_success'),
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.check_circle_rounded,
          color: Color(0xFF4ADE80),
          size: 38,
        ),
        const SizedBox(height: 6),
        Text(
          s.playerGestureNiceFeedback,
          style: GoogleFonts.plusJakartaSans(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  /// Minimalist Mobile / Touch visual: subtle double-tap concentric ripple +
  /// clean touch icon + concise label (`-10s`, `2×`, `+10s`).
  Widget _buildMinimalMobilePulse({required bool compact}) {
    final size = compact ? 68.0 : 84.0;
    final String tag = _activeZone == PlayerDoubleTapZone.left
        ? '-10s'
        : (_activeZone == PlayerDoubleTapZone.right ? '+10s' : '2×');

    return AnimatedBuilder(
      key: ValueKey<String>('mobile_hint_$_stepIndex'),
      animation: _hintController,
      builder: (context, _) {
        final v = _hintController.value;
        final tap1 = ((v - 0.06) / 0.28).clamp(0.0, 1.0);
        final tap2 = ((v - 0.34) / 0.32).clamp(0.0, 1.0);
        final isPressed =
            (v >= 0.06 && v <= 0.16) || (v >= 0.34 && v <= 0.44);

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: size,
              height: size,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (tap1 > 0 && tap1 < 1)
                    Transform.scale(
                      scale: 0.45 + (Curves.easeOut.transform(tap1) * 0.85),
                      child: Container(
                        width: size * 0.84,
                        height: size * 0.84,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.primary.withValues(
                              alpha: (1.0 - tap1) * 0.75,
                            ),
                            width: 1.8,
                          ),
                        ),
                      ),
                    ),
                  if (tap2 > 0 && tap2 < 1)
                    Transform.scale(
                      scale: 0.45 + (Curves.easeOut.transform(tap2) * 0.95),
                      child: Container(
                        width: size * 0.84,
                        height: size * 0.84,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(
                              alpha: (1.0 - tap2) * 0.7,
                            ),
                            width: 1.6,
                          ),
                        ),
                      ),
                    ),
                  AnimatedScale(
                    scale: isPressed ? 0.86 : 1.0,
                    duration: const Duration(milliseconds: 90),
                    child: Icon(
                      Icons.touch_app_rounded,
                      color: Colors.white,
                      size: compact ? 28 : 34,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              tag,
              style: GoogleFonts.plusJakartaSans(
                color: AppColors.primary,
                fontSize: compact ? 12 : 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        );
      },
    );
  }

  /// Minimalist Windows / Desktop visual: clean outlined keycap (`←`, `SPACE`, `→`)
  /// with gentle press dip and amber highlight (no touch icon, no clutter).
  Widget _buildMinimalDesktopKeycap({required bool compact}) {
    final bool isSpace = _activeZone == PlayerDoubleTapZone.center;
    final String tag = _activeZone == PlayerDoubleTapZone.left
        ? '-10s'
        : (isSpace ? 'Play / Pause' : '+10s');

    return AnimatedBuilder(
      key: ValueKey<String>('desktop_keycap_$_stepIndex'),
      animation: _hintController,
      builder: (context, _) {
        final v = _hintController.value;
        final pressPhase = ((v - 0.15) / 0.30).clamp(0.0, 1.0);
        final pressDepth = math.sin(pressPhase * math.pi);

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Transform.translate(
              offset: Offset(0, pressDepth * 4.0),
              child: Container(
                key: Key('player_tutorial_keycap_$_stepIndex'),
                width: isSpace ? (compact ? 116 : 142) : (compact ? 56 : 66),
                height: compact ? 44 : 52,
                decoration: BoxDecoration(
                  color: Color.lerp(
                    Colors.white.withValues(alpha: 0.06),
                    AppColors.primary.withValues(alpha: 0.22),
                    pressDepth,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Color.lerp(
                      Colors.white38,
                      AppColors.primary,
                      pressDepth,
                    )!,
                    width: 1.5,
                  ),
                ),
                child: Center(
                  child: isSpace
                      ? Text(
                          'SPACE',
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontSize: compact ? 12 : 13.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 2.0,
                          ),
                        )
                      : Icon(
                          _activeZone == PlayerDoubleTapZone.left
                              ? Icons.arrow_back_rounded
                              : Icons.arrow_forward_rounded,
                          color: Colors.white,
                          size: compact ? 22 : 26,
                        ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              tag,
              style: GoogleFonts.plusJakartaSans(
                color: AppColors.primary,
                fontSize: compact ? 12 : 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        );
      },
    );
  }
}
