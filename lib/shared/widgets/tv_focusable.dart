import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../app/theme/app_colors.dart';
import '../../app/theme/cineva_tokens.dart';

/// Reusable focusable wrapper for Android TV D-Pad and Desktop keyboard/pointer navigation.
///
/// Unslop motion & focus design:
/// - Desktop pointer hover: quiet hairline highlight with zero jumpy card scaling or colored glow.
/// - Keyboard / Android TV D-Pad focus: crisp 1.5px focus ring and subtle micro-lift (max 1.02x).
/// - Unified `CinevaTokens.curve` (`Cubic(0.22, 1, 0.36, 1)`) at 140ms.
class TvFocusable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final FocusNode? focusNode;
  final bool autofocus;
  final double focusedScale;
  final double? scaleOnFocus;
  final Color? glowColor;
  final double glowBlurRadius;
  final double glowSpreadRadius;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry padding;
  final ValueChanged<bool>? onFocusChange;
  final bool showFocusBorder;

  const TvFocusable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.focusNode,
    this.autofocus = false,
    this.focusedScale = 1.06,
    this.scaleOnFocus,
    this.glowColor,
    this.glowBlurRadius = 16.0,
    this.glowSpreadRadius = 1.0,
    this.borderRadius,
    this.padding = EdgeInsets.zero,
    this.onFocusChange,
    this.showFocusBorder = true,
  });

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  late FocusNode _focusNode;
  bool _isFocused = false;
  bool _isHovered = false;

  @override
  void initState() {
    super.initState();
    _focusNode = widget.focusNode ?? FocusNode();
    _focusNode.addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(TvFocusable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusNode != oldWidget.focusNode) {
      oldWidget.focusNode?.removeListener(_handleFocusChange);
      _focusNode = widget.focusNode ?? FocusNode();
      _focusNode.addListener(_handleFocusChange);
    }
  }

  @override
  void dispose() {
    if (widget.focusNode == null) {
      _focusNode.dispose();
    } else {
      _focusNode.removeListener(_handleFocusChange);
    }
    super.dispose();
  }

  void _handleFocusChange() {
    if (!mounted) return;
    final hasFocus = _focusNode.hasFocus;
    if (_isFocused != hasFocus) {
      setState(() {
        _isFocused = hasFocus;
      });
      widget.onFocusChange?.call(hasFocus);

      if (hasFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          try {
            Scrollable.ensureVisible(
              context,
              alignment: 0.45,
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
            );
          } catch (_) {}
        });
      }
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent) {
      final key = event.logicalKey;
      if (key == LogicalKeyboardKey.select ||
          key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter ||
          key == LogicalKeyboardKey.space ||
          key == LogicalKeyboardKey.gameButtonA) {
        if (widget.onTap != null) {
          widget.onTap!.call();
          return KeyEventResult.handled;
        }
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final effectiveFocusColor = widget.glowColor ?? AppColors.primary;
    final radius = widget.borderRadius ??
        BorderRadius.circular(CinevaTokens.radiusCard);
    // Keep hover calm (1.0x) and reserve gentle micro-lift (max 1.02x) for D-Pad / keyboard focus only
    final requestedFocusScale = (widget.scaleOnFocus ?? widget.focusedScale)
        .clamp(1.0, 1.02);
    final targetScale = _isFocused ? requestedFocusScale : 1.0;

    return Focus(
      focusNode: _focusNode,
      autofocus: widget.autofocus,
      canRequestFocus: widget.onTap != null || widget.onLongPress != null,
      onKeyEvent: _handleKeyEvent,
      child: MouseRegion(
        cursor: widget.onTap != null
            ? SystemMouseCursors.click
            : MouseCursor.defer,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: widget.padding,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 1.0, end: targetScale),
              duration: CinevaTokens.durationFast,
              curve: CinevaTokens.curve,
              builder: (context, scale, child) {
                return Transform.scale(
                  scale: scale,
                  alignment: Alignment.center,
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      // Child content
                      widget.child,
                      // Subtle hover hairline tint (Desktop pointer) without colored glow
                      if (_isHovered && !_isFocused && widget.showFocusBorder)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: AnimatedContainer(
                              duration: CinevaTokens.durationFast,
                              curve: CinevaTokens.curve,
                              decoration: BoxDecoration(
                                borderRadius: radius,
                                color: AppColors.textPrimary.withValues(
                                  alpha: 0.03,
                                ),
                                border: Border.all(
                                  color: AppColors.borderFocused,
                                  width: 1.0,
                                ),
                              ),
                            ),
                          ),
                        ),
                      // Crisp focus ring for Keyboard & Android TV D-Pad navigation
                      if (_isFocused && widget.showFocusBorder)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: radius,
                                border: Border.all(
                                  color: effectiveFocusColor,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
