import 'package:flutter/material.dart';

/// Adaptive Color Palette for Cineva:
/// - Dark Mode ("Private Screening Room"): matte graphite ramp (`#0C0C0D`, `#18181B`, `#232327`)
///   with Tungsten Amber (`#F59E0B`) accent.
/// - Light Mode ("Warm Alabaster Editorial"): warm alabaster canvas (`#F6F5F2`), crisp white cards
///   (`#FFFFFF`), deep charcoal ink (`#141416`), and bright Tungsten Amber (`#F59E0B`).
/// - Dedicated `dark*` constants preserve Cinema Dark surfaces on video player screens.
class AppColors {
  AppColors._();

  static bool _isLight = false;

  static bool get isLight => _isLight;

  static void setBrightness(Brightness brightness) {
    _isLight = brightness == Brightness.light;
  }

  // ── Fixed Cinema Dark Constants (Always Dark for Video Playback & Story) ──
  static const Color darkBackground = Color(0xFF0C0C0D);
  static const Color darkSurface = Color(0xFF18181B);
  static const Color darkSurfaceVariant = Color(0xFF1D1D20);
  static const Color darkSurfaceElevated = Color(0xFF232327);
  static const Color darkTextPrimary = Color(0xFFF2F0EC);
  static const Color darkTextSecondary = Color(0xFFA1A09C);
  static const Color darkTextMuted = Color(0xFF787773);
  static const Color darkHairline = Color(0x14F2F0EC);

  // ── Signature Accent (Tungsten Amber) ──
  static Color get primary => const Color(0xFFF59E0B);
  static const Color primaryDark = Color(0xFFB45309);
  static Color get primaryLight => const Color(0xFFFBBF24);
  static Color get primaryVibrant => primary;

  static Color get accent => primary;
  static const Color accentDark = Color(0xFFB45309);
  static const Color accentLight = Color(0xFFFCD34D);

  // ── High-Contrast Primary Button (Off-White on Dark / Charcoal on Light) ──
  static Color get primaryActionBg =>
      _isLight ? const Color(0xFF141416) : const Color(0xFFF2F0EC);
  static Color get primaryActionFg =>
      _isLight ? const Color(0xFFF6F5F2) : const Color(0xFF0C0C0D);

  // ── Neutral Surface Ramp ──
  static Color get chromeRail =>
      _isLight ? const Color(0xFFFFFFFF) : const Color(0xFF0C0C0D);
  static Color get background =>
      _isLight ? const Color(0xFFF6F5F2) : const Color(0xFF0C0C0D);
  static Color get canvas =>
      _isLight ? const Color(0xFFF6F5F2) : const Color(0xFF0C0C0D);
  static Color get surface =>
      _isLight ? const Color(0xFFFFFFFF) : const Color(0xFF18181B);
  static Color get surfaceVariant =>
      _isLight ? const Color(0xFFEFECE6) : const Color(0xFF1D1D20);
  static Color get surfaceElevated =>
      _isLight ? const Color(0xFFE7E3DA) : const Color(0xFF232327);
  static Color get surfaceGlass =>
      _isLight ? const Color(0xF2FFFFFF) : const Color(0xEB18181B);

  // ── Quiet Hairlines & Subtle Fills ──
  static Color get hairline =>
      _isLight ? const Color(0x14141416) : const Color(0x14F2F0EC);
  static Color get borderSubtle => hairline;
  static Color get borderFocused =>
      _isLight ? const Color(0x2E141416) : const Color(0x2EF2F0EC);
  static Color get borderGlow =>
      _isLight ? const Color(0x59F59E0B) : const Color(0x4DF59E0B);
  static Color get subtleFill =>
      _isLight ? const Color(0x0A141416) : const Color(0x0DF2F0EC);
  static Color get subtleFillStrong =>
      _isLight ? const Color(0x14141416) : const Color(0x14F2F0EC);

  // ── Three Neutral Text Roles ──
  static Color get textPrimary =>
      _isLight ? const Color(0xFF141416) : const Color(0xFFF2F0EC);
  static Color get textSecondary =>
      _isLight ? const Color(0xFF52525B) : const Color(0xFFA1A09C);
  static Color get textMuted =>
      _isLight ? const Color(0xFF71717A) : const Color(0xFF787773);

  // ── Semantic Colors ──
  static Color get error =>
      _isLight ? const Color(0xFFDC2626) : const Color(0xFFE5484D);
  static Color get success =>
      _isLight ? const Color(0xFF16A34A) : const Color(0xFF4CC38A);
  static Color get warning => primary;
  static Color get info =>
      _isLight ? const Color(0xFF2563EB) : const Color(0xFF60A5FA);
  static Color get star => primary;

  // ── Subtle Single-Tone Gradients ──
  static LinearGradient get primaryGradient => LinearGradient(
        colors: _isLight
            ? const [Color(0xFFFBBF24), Color(0xFFF59E0B)]
            : const [Color(0xFFF59E0B), Color(0xFFD97706)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      );

  static LinearGradient get cardGradient => LinearGradient(
        colors: _isLight
            ? const [Color(0xFFFFFFFF), Color(0xFFF9F8F5)]
            : const [Color(0xFF1A1A1D), Color(0xFF161619)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      );

  /// Photo legibility overlay on Hero/Backdrop posters.
  static LinearGradient get heroOverlay => LinearGradient(
        colors: _isLight
            ? const [Colors.transparent, Color(0x99F6F5F2), Color(0xFFF6F5F2)]
            : const [Colors.transparent, Color(0x990C0C0D), Color(0xFF0C0C0D)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.65, 1.0],
      );

  static LinearGradient ambientMesh(Color tintColor, {double opacity = 0.08}) {
    final safeAlpha = opacity.clamp(0.0, _isLight ? 0.08 : 0.12);
    return LinearGradient(
      colors: [
        tintColor.withValues(alpha: safeAlpha),
        Colors.transparent,
      ],
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: const [0.0, 0.7],
    );
  }

  static RadialGradient ambientRadial(Color tintColor, {double opacity = 0.10}) {
    final safeAlpha = opacity.clamp(0.0, _isLight ? 0.08 : 0.12);
    return RadialGradient(
      center: const Alignment(0.0, -0.2),
      radius: 0.9,
      colors: [
        tintColor.withValues(alpha: safeAlpha),
        Colors.transparent,
      ],
      stops: const [0.0, 0.8],
    );
  }

  // ── Shimmer Effects ──
  static Color get shimmerBase =>
      _isLight ? const Color(0xFFEAE6DF) : const Color(0xFF18181B);
  static Color get shimmerHighlight =>
      _isLight ? const Color(0xFFF7F5F1) : const Color(0xFF252529);
}
