import 'package:flutter/material.dart';

/// Centralized design tokens for Cineva's Unslop "Private Screening Room" system.
///
/// Built on:
/// - Strict 4px spacing scale (4, 8, 12, 16, 20, 24, 32, 40, 48)
/// - Nested radius math (inner = outer - padding, min 4px)
/// - One easing curve across the interface: `Cubic(0.22, 1, 0.36, 1)`
/// - Tabular figures (`tnum`) for all ratings, years, durations, and counts
class CinevaTokens {
  CinevaTokens._();

  // ── 4px Spacing Scale ──
  static const double s4 = 4.0;
  static const double s8 = 8.0;
  static const double s12 = 12.0;
  static const double s16 = 16.0;
  static const double s20 = 20.0;
  static const double s24 = 24.0;
  static const double s32 = 32.0;
  static const double s40 = 40.0;
  static const double s48 = 48.0;

  // ── Nested Radius Scale ──
  static const double radiusTag = 6.0;
  static const double radiusControl = 10.0;
  static const double radiusCard = 12.0;
  static const double radiusPanel = 16.0;
  static const double radiusSheet = 20.0;

  /// Computes nested inner radius (`outer - padding`), clamped to at least 4px.
  static double nestedRadius(double outer, double padding) {
    final inner = outer - padding;
    return inner < 4.0 ? 4.0 : inner;
  }

  // ── Motion System (Single Curve & Deliberate Durations) ──
  static const Curve curve = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Duration durationFast = Duration(milliseconds: 140);
  static const Duration durationMedium = Duration(milliseconds: 200);
  static const Duration durationSlow = Duration(milliseconds: 320);

  // ── Tabular Figures for Consistent Numeric Alignment ──
  static const List<FontFeature> tabularFigures = <FontFeature>[
    FontFeature.tabularFigures(),
  ];
}

