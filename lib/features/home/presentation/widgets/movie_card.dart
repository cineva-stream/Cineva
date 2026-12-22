import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/cineva_tokens.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../../core/utils/tmdb_genres.dart';
import '../../../../shared/widgets/tv_focusable.dart';
import '../../domain/entities/movie.dart';

/// Clean, modern movie poster card with metadata below the poster.
///
/// Features:
/// - 100% pure poster image without dark vignette or gradient overlays
/// - Minimalist TMDb rating badge on the poster (semi-transparent black, borderless)
/// - Movie title and genre/year positioned cleanly below the poster
class MovieCard extends ConsumerWidget {
  final Movie movie;
  final double width;
  final double? height;
  final bool showBadge; // Kept for backwards compatibility
  final bool showRating;
  final bool isTv;
  final VoidCallback? onTap;

  const MovieCard({
    super.key,
    required this.movie,
    this.width = 135,
    this.height = 245,
    this.showBadge = true,
    this.showRating = true,
    this.isTv = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appStringsProvider);
    final effectiveIsTv = isTv || movie.mediaType == 'tv';
    final primaryGenre = TmdbGenres.getPrimaryGenre(
      movie.genreIds,
      fallback: effectiveIsTv
          ? (movie.originCountry.contains('JP')
                ? s.tr('Anime', 'Anime', 'एनीमे')
                : s.tr('Serial TV', 'TV Show', 'टीवी शो'))
          : s.tr('Film', 'Movie', 'फ़िल्म'),
      isIndonesian: s.isIndonesian,
      language: s.language,
    );

    return RepaintBoundary(
      child: TvFocusable(
        focusedScale: 1.02,
        borderRadius: BorderRadius.circular(CinevaTokens.radiusCard),
        onTap: onTap ??
            () {
              if (effectiveIsTv) {
                context.push('/tv/${movie.id}');
              } else {
                context.push('/movie/${movie.id}');
              }
            },
        child: SizedBox(
          width: width,
          height: height,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // ── Pure Poster Artwork Container (12px radius + quiet 8% hairline) ──
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(CinevaTokens.radiusCard),
                    border: Border.all(
                      color: AppColors.hairline,
                      width: 1.0,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(CinevaTokens.radiusCard),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // ── Pure Poster Image (No gradient / vignette) ──
                        CachedNetworkImage(
                          imageUrl: ApiConstants.imageUrl(
                            movie.posterPath,
                            size: ApiConstants.posterMedium,
                          ),
                          memCacheWidth: 270,
                          memCacheHeight: 410,
                          fit: BoxFit.cover,
                          placeholder: (context, url) => Container(
                            color: AppColors.surface,
                            child: Center(
                              child: Icon(
                                isTv ? Icons.tv_rounded : Icons.movie_outlined,
                                color: AppColors.textMuted,
                                size: 24,
                              ),
                            ),
                          ),
                          errorWidget: (context, url, error) => Container(
                            color: AppColors.surface,
                            child: Center(
                              child: Icon(
                                isTv ? Icons.tv_off_outlined : Icons.broken_image_outlined,
                                color: AppColors.textMuted,
                                size: 24,
                              ),
                            ),
                          ),
                        ),

                        // ── Quiet Rating Meta Tag (Tabular Mono Figures, Nested Radius 6px) ──
                        if (showRating && movie.voteAverage > 0)
                          Positioned(
                            top: CinevaTokens.s8,
                            right: CinevaTokens.s8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.chromeRail.withValues(alpha: 0.78),
                                borderRadius: BorderRadius.circular(CinevaTokens.radiusTag),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.star_rounded,
                                    color: AppColors.primary,
                                    size: 12,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    movie.voteAverage.toStringAsFixed(1),
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.textPrimary,
                                      fontFeatures: CinevaTokens.tabularFigures,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(height: CinevaTokens.s8),

              // ── Title Below Poster (Plus Jakarta Sans w500, 0 letter spacing) ──
              Text(
                movie.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary,
                  letterSpacing: 0,
                  height: 1.25,
                ),
              ),

              const SizedBox(height: 2),

              // ── Quiet Year & Genre Meta Row ──
              Row(
                children: [
                  if (movie.year.isNotEmpty) ...[
                    Text(
                      movie.year,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 11,
                        fontWeight: FontWeight.w400,
                        color: AppColors.textMuted,
                        fontFeatures: CinevaTokens.tabularFigures,
                      ),
                    ),
                    const SizedBox(width: CinevaTokens.s4),
                    Text(
                      '·',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(width: CinevaTokens.s4),
                  ],
                  Flexible(
                    child: Text(
                      primaryGenre,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w400,
                        color: AppColors.textSecondary,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Netflix-style Top 10 Card featuring giant rank numbers beside the poster.
class Top10MovieCard extends StatelessWidget {
  final Movie movie;
  final int rank;

  const Top10MovieCard({
    super.key,
    required this.movie,
    required this.rank,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 175,
      height: 245,
      child: Stack(
        alignment: Alignment.bottomLeft,
        children: [
          // Giant Rank Number in the background/left (Tabular Mono, Zero Glow)
          Positioned(
            left: 0,
            bottom: 22,
            child: Text(
              '$rank',
              style: GoogleFonts.jetBrainsMono(
                fontSize: 88,
                fontWeight: FontWeight.w600,
                letterSpacing: -4.0,
                color: AppColors.surfaceElevated,
                fontFeatures: CinevaTokens.tabularFigures,
              ),
            ),
          ),

          // Overlaid Movie Card offset to the right
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            child: MovieCard(
              movie: movie,
              width: 130,
              height: 245,
              showBadge: false,
              showRating: false,
            ),
          ),

          // Quiet Nested Rank Tag on the poster
          Positioned(
            top: CinevaTokens.s8,
            right: CinevaTokens.s8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.chromeRail.withValues(alpha: 0.88),
                borderRadius: BorderRadius.circular(CinevaTokens.radiusTag),
                border: Border.all(
                  color: AppColors.hairline,
                  width: 1.0,
                ),
              ),
              child: Text(
                '#$rank',
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                  fontFeatures: CinevaTokens.tabularFigures,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
