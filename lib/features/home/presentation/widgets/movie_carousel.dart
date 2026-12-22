import 'dart:async';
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
import '../../../../core/platform/device_form_factor.dart';
import '../../../../shared/widgets/tv_focusable.dart';
import '../../domain/entities/movie.dart';

/// Top-tier Cinematic Hero Billboard Carousel showcasing featured/trending titles.
///
/// Features:
/// - Desktop (Widescreen) & Android TV responsive layout (up to 490px height)
/// - Left-to-right cinematic gradient vignette with rich overview and natural button widths
/// - Interactive desktop/TV chevron slide navigation buttons
/// - 5-second automated cinematic slide transition
/// - Cinema Amber trending badge & quality pills (4K Ultra HD, HDR10)
/// - Prominent dual CTA buttons ("Nonton Sekarang" & "Detail") with D-Pad focus & hover glow
/// - Smooth animated page indicator pills
class MovieCarousel extends ConsumerStatefulWidget {
  final List<Movie> movies;

  const MovieCarousel({super.key, required this.movies});

  @override
  ConsumerState<MovieCarousel> createState() => _MovieCarouselState();
}

class _MovieCarouselState extends ConsumerState<MovieCarousel> {
  late final PageController _pageController;
  int _currentPage = 0;
  Timer? _autoSlideTimer;
  bool _isFocusInside = false;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(viewportFraction: 1.0);
    _startAutoSlide();
  }

  void _startAutoSlide() {
    _autoSlideTimer?.cancel();
    if (_isFocusInside) return;
    _autoSlideTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted || !_pageController.hasClients || _isFocusInside) return;
      final count = widget.movies.take(10).length;
      if (count <= 1) return;
      final nextPage = (_currentPage + 1) % count;
      _pageController.animateToPage(
        nextPage,
        duration: const Duration(milliseconds: 650),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  void _onFocusChanged(bool hasFocus) {
    _isFocusInside = hasFocus;
    if (hasFocus) {
      _autoSlideTimer?.cancel();
    } else {
      _startAutoSlide();
    }
  }

  void _goToPrevious(int count) {
    if (!_pageController.hasClients || count <= 1) return;
    final prevPage = (_currentPage - 1 + count) % count;
    _pageController.animateToPage(
      prevPage,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeInOutCubic,
    );
  }

  void _goToNext(int count) {
    if (!_pageController.hasClients || count <= 1) return;
    final nextPage = (_currentPage + 1) % count;
    _pageController.animateToPage(
      nextPage,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeInOutCubic,
    );
  }

  @override
  void dispose() {
    _autoSlideTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final movies = widget.movies.take(10).toList();
    if (movies.isEmpty) return const SizedBox.shrink();

    final screenWidth = MediaQuery.sizeOf(context).width;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final isTv = ref.watch(isTvProvider);
    final isWide = isWideScreenLayout(context, isTv: isTv);
    final isCompact = screenWidth < 360 || screenHeight < 700;
    final carouselHeight = isWide
        ? (screenWidth < 920 ? 390.0 : (screenHeight < 650 ? 400.0 : 490.0))
        : (isCompact ? 375.0 : 430.0);

    return Column(
      children: [
        SizedBox(
          height: carouselHeight,
          child: Stack(
            children: [
              PageView.builder(
                controller: _pageController,
                onPageChanged: (index) {
                  setState(() => _currentPage = index);
                  _startAutoSlide();
                },
                itemCount: movies.length,
                itemBuilder: (context, index) {
                  final movie = movies[index];
                  final genreText = TmdbGenres.getFormattedGenres(
                    movie.genreIds,
                    limit: 3,
                    isIndonesian: s.isIndonesian,
                    language: s.language,
                  );

                  return AnimatedPadding(
                    duration: const Duration(milliseconds: 300),
                    padding: EdgeInsets.symmetric(
                      horizontal: isWide ? 0 : 5,
                      vertical: _currentPage == index ? 0 : (isWide ? 2 : 6),
                    ),
                    child: GestureDetector(
                      onTap: () => context.push(movie.mediaType == 'tv' ? '/tv/${movie.id}' : '/movie/${movie.id}'),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          isWide ? CinevaTokens.radiusPanel : CinevaTokens.radiusCard,
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // ── High-Res Backdrop Image ──
                            CachedNetworkImage(
                              imageUrl: ApiConstants.imageUrl(
                                movie.backdropPath ?? movie.posterPath,
                                size: isWide ? ApiConstants.backdropOriginal : ApiConstants.backdropLarge,
                              ),
                              memCacheWidth: isWide ? 1920 : 800,
                              fit: BoxFit.cover,
                              placeholder: (context, url) => Container(
                                color: AppColors.surfaceVariant,
                                child: Center(
                                  child: Icon(Icons.movie, size: 48, color: AppColors.textMuted),
                                ),
                              ),
                              errorWidget: (context, url, error) => Container(
                                color: AppColors.surfaceVariant,
                                child: Icon(Icons.movie, size: 48, color: AppColors.textMuted),
                              ),
                            ),

                            // ── Multi-Layer Cinematic Vignette ──
                            if (isWide) ...[
                              // Strong horizontal left vignette for widescreen readability
                              Container(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.centerLeft,
                                    end: Alignment.centerRight,
                                    stops: const [0.0, 0.40, 0.70, 1.0],
                                    colors: [
                                      AppColors.isLight
                                          ? AppColors.background.withValues(alpha: 0.95)
                                          : Colors.black.withValues(alpha: 0.94),
                                      AppColors.isLight
                                          ? AppColors.background.withValues(alpha: 0.80)
                                          : Colors.black.withValues(alpha: 0.75),
                                      AppColors.isLight
                                          ? AppColors.background.withValues(alpha: 0.25)
                                          : Colors.black.withValues(alpha: 0.20),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                              // Bottom vignette
                              Container(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.bottomCenter,
                                    end: Alignment.topCenter,
                                    stops: const [0.0, 0.35, 1.0],
                                    colors: [
                                      AppColors.background,
                                      AppColors.background.withValues(alpha: 0.70),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                            ] else ...[
                              // Mobile vertical vignette
                              Container(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    stops: const [0.0, 0.25, 0.55, 0.82, 1.0],
                                    colors: [
                                      AppColors.isLight
                                          ? AppColors.background.withValues(alpha: 0.55)
                                          : Colors.black.withValues(alpha: 0.55),
                                      Colors.transparent,
                                      AppColors.isLight
                                          ? AppColors.background.withValues(alpha: 0.45)
                                          : Colors.black.withValues(alpha: 0.4),
                                      AppColors.background.withValues(alpha: 0.92),
                                      AppColors.background,
                                    ],
                                  ),
                                ),
                              ),
                            ],

                            // Top gradient shadow for contrast
                            Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  stops: const [0.0, 0.22],
                                  colors: [
                                    AppColors.isLight
                                        ? AppColors.background.withValues(alpha: 0.55)
                                        : Colors.black.withValues(alpha: 0.5),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                            ),

                            // ── Billboard Content Overlay ──
                            Positioned(
                              bottom: isWide ? CinevaTokens.s32 : CinevaTokens.s20,
                              left: isWide ? CinevaTokens.s32 : CinevaTokens.s16,
                              right: isWide ? null : CinevaTokens.s16,
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: isWide ? 600 : double.infinity,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    // Quiet Sentence-Case Context Label (Single Signature Dot, Zero Pill Clutter)
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 6,
                                          height: 6,
                                          decoration: BoxDecoration(
                                            color: AppColors.primary,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: CinevaTokens.s8),
                                        Text(
                                          movie.mediaType == 'tv'
                                              ? s.tr(
                                                  'Serial populer #${index + 1}',
                                                  'Popular series #${index + 1}',
                                                  'लोकप्रिय सीरीज़ #${index + 1}',
                                                )
                                              : s.tr(
                                                  'Sedang tren #${index + 1}',
                                                  'Trending #${index + 1}',
                                                  'ट्रेंडिंग #${index + 1}',
                                                ),
                                          style: GoogleFonts.plusJakartaSans(
                                            color: AppColors.textPrimary,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                            letterSpacing: 0,
                                            fontFeatures: CinevaTokens.tabularFigures,
                                          ),
                                        ),
                                      ],
                                    ),

                                    const SizedBox(height: CinevaTokens.s8),

                                    // Movie Title (Weight 600, Calm Optical Contrast)
                                    Text(
                                      movie.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: isWide ? 36 : (isCompact ? 22 : 26),
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.textPrimary,
                                        height: 1.12,
                                        letterSpacing: isWide ? -0.6 : -0.3,
                                        shadows: AppColors.isLight
                                            ? null
                                            : [
                                                Shadow(
                                                  color: Colors.black.withValues(alpha: 0.65),
                                                  blurRadius: 12,
                                                  offset: const Offset(0, 2),
                                                ),
                                              ],
                                      ),
                                    ),

                                    const SizedBox(height: CinevaTokens.s8),

                                    // Metadata Info Row (Tabular Rating, Year, Genres)
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.star_rounded,
                                          color: AppColors.primary,
                                          size: 16,
                                        ),
                                        const SizedBox(width: CinevaTokens.s4),
                                        Text(
                                          movie.voteAverage.toStringAsFixed(1),
                                          style: GoogleFonts.jetBrainsMono(
                                            color: AppColors.textPrimary,
                                            fontWeight: FontWeight.w500,
                                            fontSize: 12.5,
                                            fontFeatures: CinevaTokens.tabularFigures,
                                          ),
                                        ),
                                        if (movie.year.isNotEmpty) ...[
                                          _buildDotDivider(),
                                          Text(
                                            movie.year,
                                            style: GoogleFonts.jetBrainsMono(
                                              color: AppColors.textSecondary,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w400,
                                              fontFeatures: CinevaTokens.tabularFigures,
                                            ),
                                          ),
                                        ],
                                        if (genreText.isNotEmpty) ...[
                                          _buildDotDivider(),
                                          Flexible(
                                            child: Text(
                                              genreText,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.plusJakartaSans(
                                                color: AppColors.textSecondary,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w400,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),

                                    // Widescreen Synopsis Snippet
                                    if (isWide && movie.overview.isNotEmpty) ...[
                                      const SizedBox(height: CinevaTokens.s12),
                                      Text(
                                        movie.overview,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 14,
                                          height: 1.5,
                                          color: AppColors.textSecondary,
                                          fontWeight: FontWeight.w400,
                                        ),
                                      ),
                                    ],

                                    SizedBox(height: isWide ? CinevaTokens.s20 : CinevaTokens.s16),

                                    // Action Buttons Row (One Primary Off-White Action + One Quiet Secondary Action)
                                    if (isWide) ...[
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          TvFocusable(
                                            focusedScale: 1.02,
                                            borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                                            onFocusChange: _onFocusChanged,
                                            onTap: () => context.push(movie.mediaType == 'tv' ? '/tv/${movie.id}' : '/movie/${movie.id}'),
                                            child: Container(
                                              height: 44,
                                              padding: const EdgeInsets.symmetric(horizontal: CinevaTokens.s20),
                                              decoration: BoxDecoration(
                                                color: AppColors.primaryActionBg,
                                                borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    Icons.play_arrow_rounded,
                                                    color: AppColors.primaryActionFg,
                                                    size: 20,
                                                  ),
                                                  const SizedBox(width: CinevaTokens.s8),
                                                  Text(
                                                    s.homeWatchNow,
                                                    style: GoogleFonts.plusJakartaSans(
                                                      color: AppColors.primaryActionFg,
                                                      fontWeight: FontWeight.w600,
                                                      fontSize: 14,
                                                      letterSpacing: 0,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: CinevaTokens.s12),
                                          TvFocusable(
                                            focusedScale: 1.02,
                                            borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                                            onFocusChange: _onFocusChanged,
                                            onTap: () => context.push(movie.mediaType == 'tv' ? '/tv/${movie.id}' : '/movie/${movie.id}'),
                                            child: Container(
                                              height: 44,
                                              padding: const EdgeInsets.symmetric(horizontal: CinevaTokens.s20),
                                              decoration: BoxDecoration(
                                                color: AppColors.surfaceElevated.withValues(alpha: 0.82),
                                                borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                                                border: Border.all(
                                                  color: AppColors.borderFocused,
                                                  width: 1,
                                                ),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    Icons.info_outline_rounded,
                                                    color: AppColors.textPrimary,
                                                    size: 18,
                                                  ),
                                                  const SizedBox(width: CinevaTokens.s8),
                                                  Text(
                                                    s.homeDetail,
                                                    style: GoogleFonts.plusJakartaSans(
                                                      color: AppColors.textPrimary,
                                                      fontWeight: FontWeight.w500,
                                                      fontSize: 14,
                                                      letterSpacing: 0,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ] else ...[
                                      Row(
                                        children: [
                                          Expanded(
                                            flex: 6,
                                            child: SizedBox(
                                              height: 44,
                                              child: ElevatedButton.icon(
                                                onPressed: () => context.push(movie.mediaType == 'tv' ? '/tv/${movie.id}' : '/movie/${movie.id}'),
                                                icon: Icon(
                                                  Icons.play_arrow_rounded,
                                                  color: AppColors.primaryActionFg,
                                                  size: 20,
                                                ),
                                                label: Text(
                                                  s.homeWatchNow,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: GoogleFonts.plusJakartaSans(
                                                    color: AppColors.primaryActionFg,
                                                    fontWeight: FontWeight.w600,
                                                    fontSize: isCompact ? 13 : 14,
                                                    letterSpacing: 0,
                                                  ),
                                                ),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: AppColors.primaryActionBg,
                                                  foregroundColor: AppColors.primaryActionFg,
                                                  elevation: 0,
                                                  padding: const EdgeInsets.symmetric(horizontal: CinevaTokens.s16),
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: CinevaTokens.s8),
                                          Expanded(
                                            flex: 4,
                                            child: SizedBox(
                                              height: 44,
                                              child: OutlinedButton.icon(
                                                onPressed: () => context.push(movie.mediaType == 'tv' ? '/tv/${movie.id}' : '/movie/${movie.id}'),
                                                icon: Icon(
                                                  Icons.info_outline_rounded,
                                                  color: AppColors.textPrimary,
                                                  size: 16,
                                                ),
                                                label: Text(
                                                  s.homeDetail,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: GoogleFonts.plusJakartaSans(
                                                    color: AppColors.textPrimary,
                                                    fontWeight: FontWeight.w500,
                                                    fontSize: isCompact ? 13 : 14,
                                                    letterSpacing: 0,
                                                  ),
                                                ),
                                                style: OutlinedButton.styleFrom(
                                                  backgroundColor: AppColors.surfaceElevated.withValues(alpha: 0.78),
                                                  side: BorderSide(
                                                    color: AppColors.borderFocused,
                                                    width: 1,
                                                  ),
                                                  padding: const EdgeInsets.symmetric(horizontal: CinevaTokens.s12),
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),

              // Widescreen Side Navigation Chevrons
              if (isWide && movies.length > 1) ...[
                Positioned(
                  left: 20,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: TvFocusable(
                      focusedScale: 1.15,
                      glowBlurRadius: 12,
                      borderRadius: BorderRadius.circular(22),
                      onTap: () => _goToPrevious(movies.length),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppColors.isLight
                              ? AppColors.surface.withValues(alpha: 0.9)
                              : Colors.black.withValues(alpha: 0.55),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.borderFocused,
                            width: 1,
                          ),
                        ),
                        child: Icon(
                          Icons.chevron_left_rounded,
                          color: AppColors.isLight
                              ? AppColors.textPrimary
                              : Colors.white,
                          size: 28,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 20,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: TvFocusable(
                      focusedScale: 1.15,
                      glowBlurRadius: 12,
                      borderRadius: BorderRadius.circular(22),
                      onTap: () => _goToNext(movies.length),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppColors.isLight
                              ? AppColors.surface.withValues(alpha: 0.9)
                              : Colors.black.withValues(alpha: 0.55),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.borderFocused,
                            width: 1,
                          ),
                        ),
                        child: Icon(
                          Icons.chevron_right_rounded,
                          color: AppColors.isLight
                              ? AppColors.textPrimary
                              : Colors.white,
                          size: 28,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),

        // Page Indicator Capsule
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              movies.length,
              (index) => AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: _currentPage == index ? 22 : 6,
                height: 4,
                decoration: BoxDecoration(
                  color: _currentPage == index
                      ? AppColors.primary
                      : AppColors.textMuted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDotDivider() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8),
      width: 3.5,
      height: 3.5,
      decoration: BoxDecoration(
        color: AppColors.textMuted,
        shape: BoxShape.circle,
      ),
    );
  }
}
