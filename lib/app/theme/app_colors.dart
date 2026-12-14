import 'package:flutter/material.dart';

/// Refined Color Palette for Cineva ("Private Screening Room" Graphite System).
///
/// Built following Unslop principles:
/// - One matte graphite neutral ramp (`#0C0C0D`, `#111113`, `#18181B`, `#222226`)
///   so film posters and backdrops carry the color instead of the chrome.
/// - Three clear text roles (`#F2F0EC`, `#A1A09C`, `#787773`).
/// - One focal signature accent: Tungsten Amber (`#F59E0B`), used sparingly
///   for active selection, live indicators, and key focus states.
/// - Quiet hairlines (`8%` primary text opacity) for depth instead of colored glows.
class AppColors {
  AppColors._();

  // ── Signature Accent (Tungsten Amber) ──
  static const Color primary = Color(0xFFF59E0B);       // Tungsten Amber
  static const Color primaryDark = Color(0xFFD97706);
  static const Color primaryLight = Color(0xFFFBBF24);
  static const Color primaryVibrant = Color(0xFFF59E0B);

  static const Color accent = Color(0xFFF59E0B);
  static const Color accentDark = Color(0xFFB45309);
  static const Color accentLight = Color(0xFFFCD34D);

  // ── Quiet High-Contrast Primary Button on Dark (Off-White + Matte Dark Ink) ──
  static const Color primaryActionBg = Color(0xFFF2F0EC);
  static const Color primaryActionFg = Color(0xFF0C0C0D);

  // ── Graphite Neutral Surface Ramp (Screening Room — Unified Pure Black) ──
  static const Color chromeRail = Color(0xFF0C0C0D);      // Deepest surface (nav rail / bottom bar)
  static const Color background = Color(0xFF0C0C0D);      // Page background (matched with bottom nav)
  static const Color canvas = Color(0xFF0C0C0D);          // Deepest canvas
  static const Color surface = Color(0xFF18181B);         // Card surface
  static const Color surfaceVariant = Color(0xFF1D1D20);  // Secondary card / container
  static const Color surfaceElevated = Color(0xFF232327); // Raised / active row / input / modal
  static const Color surfaceGlass = Color(0xEB18181B);    // Solid-reading overlay surface

  // ── Quiet Hairlines (Primary Text at 8% / 18% Opacity) ──
  static const Color hairline = Color(0x14F2F0EC);        // 8% off-white hairline
  static const Color borderSubtle = Color(0x14F2F0EC);    // 8% off-white hairline
  static const Color borderFocused = Color(0x2EF2F0EC);   // 18% off-white hairline
  static const Color borderGlow = Color(0x4DF59E0B);      // Quiet amber focus ring

  // ── Three Neutral Text Roles ──
  static const Color textPrimary = Color(0xFFF2F0EC);     // Warm off-white primary text
  static const Color textSecondary = Color(0xFFA1A09C);   // Neutral secondary text
  static const Color textMuted = Color(0xFF787773);       // Muted meta & icons (~4.5:1 on dark)

  // ── Toned-Down Semantic Colors ──
  static const Color error = Color(0xFFE5484D);
  static const Color success = Color(0xFF4CC38A);
  static const Color warning = Color(0xFFF59E0B);
  static const Color info = Color(0xFF60A5FA);
  static const Color star = Color(0xFFF59E0B);

  // ── Subtle Single-Tone Gradients (Zero Hue-to-Hue Slop) ──
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  static const LinearGradient cardGradient = LinearGradient(
    colors: [Color(0xFF1A1A1D), Color(0xFF161619)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  static const LinearGradient heroOverlay = LinearGradient(
    colors: [Colors.transparent, Color(0x990C0C0D), Color(0xFF0C0C0D)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: [0.0, 0.65, 1.0],
  );

  /// Subtle neutral top scrim (kept for compatibility with callers).
  static LinearGradient ambientMesh(Color tintColor, {double opacity = 0.08}) {
    final safeAlpha = opacity.clamp(0.0, 0.12);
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

  /// Subtle neutral radial scrim (kept for compatibility; restrained opacity).
  static RadialGradient ambientRadial(Color tintColor, {double opacity = 0.10}) {
    final safeAlpha = opacity.clamp(0.0, 0.12);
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

  // ── Shimmer Effects (Neutral Graphite Steps) ──
  static const Color shimmerBase = Color(0xFF18181B);
  static const Color shimmerHighlight = Color(0xFF252529);
}
