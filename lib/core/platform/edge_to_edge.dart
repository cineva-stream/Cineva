import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme/app_colors.dart';

/// Centralized Immersive Edge-to-Edge helpers for Cineva.
///
/// Follows the `edge-to-edge` skill specification adapted to Flutter:
/// - Transparent status bar & navigation bar with light icons on dark surfaces
///   and `systemNavigationBarContrastEnforced: false`.
/// - Scrollable lists draw behind the navigation bar via `SafeArea(bottom: false)`
///   combined with bottom `contentPadding` from [scrollBottomPadding] or
///   [shellScrollBottomPadding].
/// - Modals, forms, and sheets with `TextField` account for IME insets without
///   double padding via [imeBottomPadding].
/// - Full-bleed backdrop/scrollable screens preserve status bar icon legibility
///   via [StatusBarProtection].
class CinevaEdgeToEdge {
  CinevaEdgeToEdge._();

  /// Height of the mobile bottom navigation bar (excluding system bottom inset).
  static const double mobileBottomNavHeight = 60.0;

  static const SystemUiOverlayStyle overlayStyle = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarContrastEnforced: false,
  );

  static const SystemUiOverlayStyle lightOverlayStyle = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );

  static SystemUiOverlayStyle overlayStyleFor(Brightness brightness) {
    return brightness == Brightness.light ? lightOverlayStyle : overlayStyle;
  }

  /// Bottom `contentPadding` for standalone scrollable screens (`SafeArea(bottom: false)`).
  /// Allows content to scroll smoothly behind the transparent navigation bar while
  /// keeping the last item clear and tappable.
  static double scrollBottomPadding(
    BuildContext context, {
    double extra = 24.0,
  }) {
    return MediaQuery.paddingOf(context).bottom + extra;
  }

  /// Bottom `contentPadding` for scrollable screens hosted inside [MainShell].
  /// When [hasBottomNav] is true, [MainShell]'s docked opaque bottom bar already
  /// sits below the body (with `extendBody: false`) and consumes the system bottom
  /// inset, so only clean breathing room [extra] is needed. When [hasBottomNav] is
  /// false (widescreen rail or hidden bottom bar), adds the system bottom inset so
  /// content scrolls smoothly behind the transparent gesture bar.
  static double shellScrollBottomPadding(
    BuildContext context, {
    required bool hasBottomNav,
    double extra = 24.0,
  }) {
    if (hasBottomNav) {
      return extra;
    }
    return MediaQuery.paddingOf(context).bottom + extra;
  }

  /// Bottom padding for modal bottom sheets or dialogs that contain `TextField`s.
  /// Uses `max(viewInsets.bottom, padding.bottom)` so IME and system bar insets
  /// are never double-applied.
  static double imeBottomPadding(
    BuildContext context, {
    double extra = 16.0,
  }) {
    final media = MediaQuery.of(context);
    return math.max(media.viewInsets.bottom, media.padding.bottom) + extra;
  }

  /// Horizontal safe padding for fullscreen controls (e.g. seekbars & HUD buttons)
  /// so interactive targets clear curved edges, display cutouts, and gesture zones.
  static EdgeInsets horizontalSafePadding(
    BuildContext context, {
    double min = 16.0,
  }) {
    final pad = MediaQuery.paddingOf(context);
    return EdgeInsets.only(
      left: math.max(pad.left, min),
      right: math.max(pad.right, min),
    );
  }
}

/// Subtle translucent gradient scrim behind the status bar so system clock,
/// signal, and battery icons remain legible when artwork or lists scroll behind
/// the status bar in edge-to-edge mode.
///
/// Must be placed inside a [Stack] (typically as the last overlay child).
class StatusBarProtection extends StatelessWidget {
  final Color? color;

  const StatusBarProtection({
    super.key,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    if (topInset <= 0) return const SizedBox.shrink();
    final effectiveColor = color ?? AppColors.background;
    final topAlpha = AppColors.isLight ? 0.96 : 0.92;
    final midAlpha = AppColors.isLight ? 0.65 : 0.55;

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: topInset * 1.2,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                effectiveColor.withValues(alpha: topAlpha),
                effectiveColor.withValues(alpha: midAlpha),
                effectiveColor.withValues(alpha: 0.0),
              ],
              stops: const [0.0, 0.58, 1.0],
            ),
          ),
        ),
      ),
    );
  }
}
