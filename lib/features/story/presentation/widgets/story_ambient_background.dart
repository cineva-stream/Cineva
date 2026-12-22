import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../domain/models/cineva_story_models.dart';

/// Per-slide dynamic accent palette anchored on Cineva's signature `#0C0C0D` dark canvas.
class StorySlidePalette {
  final Color primaryGlow;
  final Color secondaryGlow;
  final Color accent;

  const StorySlidePalette({
    required this.primaryGlow,
    required this.secondaryGlow,
    required this.accent,
  });

  static StorySlidePalette forSlide(StorySlideType type) {
    switch (type) {
      case StorySlideType.intro:
        return StorySlidePalette(
          primaryGlow: Color(0xFFFF6B00),
          secondaryGlow: Color(0xFFFF9E3D),
          accent: AppColors.primary,
        );
      case StorySlideType.duration:
        return const StorySlidePalette(
          primaryGlow: Color(0xFFF59E0B),
          secondaryGlow: Color(0xFFFF6B00),
          accent: Color(0xFFFBBF24),
        );
      case StorySlideType.chronotype:
        return const StorySlidePalette(
          primaryGlow: Color(0xFF6366F1),
          secondaryGlow: Color(0xFF8B5CF6),
          accent: Color(0xFFA5B4FC),
        );
      case StorySlideType.searchJourney:
        return const StorySlidePalette(
          primaryGlow: Color(0xFF14B8A6),
          secondaryGlow: Color(0xFF06B6D4),
          accent: Color(0xFF5EEAD4),
        );
      case StorySlideType.genreDna:
        return const StorySlidePalette(
          primaryGlow: Color(0xFFE11D48),
          secondaryGlow: Color(0xFFF43F5E),
          accent: Color(0xFFFB7185),
        );
      case StorySlideType.topTitles:
        return const StorySlidePalette(
          primaryGlow: Color(0xFFFF6B00),
          secondaryGlow: Color(0xFFEA580C),
          accent: Color(0xFFFDBA74),
        );
      case StorySlideType.summaryCard:
        return StorySlidePalette(
          primaryGlow: Color(0xFFFF6B00),
          secondaryGlow: Color(0xFF6366F1),
          accent: AppColors.primary,
        );
    }
  }
}

/// Cinema Dark (`#0C0C0D`) backdrop with smoothly morphing radial ambient glows
/// and optional blurred hero movie/series backdrop art.
class StoryAmbientBackground extends StatelessWidget {
  final StorySlideType slideType;
  final String? backdropPath;
  final bool showBackdropBlur;

  const StoryAmbientBackground({
    super.key,
    required this.slideType,
    this.backdropPath,
    this.showBackdropBlur = false,
  });

  @override
  Widget build(BuildContext context) {
    final palette = StorySlidePalette.forSlide(slideType);
    final hasBackdrop =
        showBackdropBlur && backdropPath != null && backdropPath!.isNotEmpty;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Pure Cineva Black base
        ColoredBox(color: AppColors.background),

        // Optional softly blurred poster/backdrop art from user's #1 watched title
        if (hasBackdrop)
          Opacity(
            opacity: 0.24,
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
              child: CachedNetworkImage(
                imageUrl: ApiConstants.imageUrl(
                  backdropPath,
                  size: ApiConstants.backdropMedium,
                ),
                fit: BoxFit.cover,
                errorWidget: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),

        // Top-left breathing dynamic ambient orb
        AnimatedContainer(
          duration: const Duration(milliseconds: 650),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(-0.75, -0.78),
              radius: 1.05,
              colors: [
                palette.primaryGlow.withValues(alpha: 0.34),
                palette.primaryGlow.withValues(alpha: 0.08),
                Colors.transparent,
              ],
            ),
          ),
        ),

        // Bottom-right secondary ambient orb
        AnimatedContainer(
          duration: const Duration(milliseconds: 650),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.85, 0.78),
              radius: 1.1,
              colors: [
                palette.secondaryGlow.withValues(alpha: 0.24),
                palette.secondaryGlow.withValues(alpha: 0.04),
                Colors.transparent,
              ],
            ),
          ),
        ),

        // Cinematic dark vignette to guarantee crisp typography readability
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                AppColors.background.withValues(alpha: 0.55),
                Colors.transparent,
                AppColors.background.withValues(alpha: 0.78),
              ],
              stops: const [0.0, 0.45, 1.0],
            ),
          ),
        ),
      ],
    );
  }
}
