import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/cineva_tokens.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../../core/platform/device_form_factor.dart';
import '../../../../shared/widgets/tv_focusable.dart';
import '../providers/home_providers.dart';

/// Highly modern, cinematic Airing Calendar promotional banner.
///
/// Supports three adaptive presentations:
/// 1. [isCompanion: true]   - Vertical companion card for Tablet, Desktop (Windows), and Android TV,
///    rendered side-by-side (stacked with WatchPartyJoinBanner) with the Hero Billboard Carousel.
/// 2. [isCompactPair: true] - Side-by-side (left-right) Bento card paired with WatchPartyJoinBanner on Mobile.
/// 3. Default               - Classic full-width horizontal banner.
class AiringCalendarBanner extends ConsumerStatefulWidget {
  final bool isCompanion;
  final bool isCompactPair;
  final double? height;

  const AiringCalendarBanner({
    super.key,
    this.isCompanion = false,
    this.isCompactPair = false,
    this.height,
  });

  @override
  ConsumerState<AiringCalendarBanner> createState() => _AiringCalendarBannerState();
}

class _AiringCalendarBannerState extends ConsumerState<AiringCalendarBanner> {
  Timer? _rotationTimer;
  int _currentIndex = 0;

  // Curated high-resolution fallback backdrops to guarantee zero blank states
  static const _defaultBackdrops = [
    '/2OMB0ynKlyIenMJWI2Dy9IWT4c.jpg', // House of the Dragon
    '/xOMo8BRK7PfcJv9JCnx7s5207c7.jpg', // Dune 2
    '/56v2ox9qag31wD9p4iNl940m8a9.jpg', // Stranger Things
    '/tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg', // Breaking Bad
    '/vIohhH61p2iWJp6VnQ67Q5o8V7y.jpg', // Naruto
  ];

  @override
  void initState() {
    super.initState();
    _rotationTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (mounted) {
        setState(() {
          _currentIndex++;
        });
      }
    });
  }

  @override
  void dispose() {
    _rotationTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final upcoming = ref.watch(upcomingMoviesProvider).valueOrNull ?? [];
    final popularTv = ref.watch(popularTvProvider).valueOrNull ?? [];
    final trendingMovies = ref.watch(trendingMoviesProvider).valueOrNull ?? [];

    // Extract non-empty backdrop and poster paths
    final dynamicImages = [
      ...upcoming.map((m) => m.backdropPath ?? m.posterPath),
      ...popularTv.map((t) => t.backdropPath ?? t.posterPath),
      ...trendingMovies.map((m) => m.backdropPath ?? m.posterPath),
    ].whereType<String>().where((p) => p.isNotEmpty).toList();

    final allImages = dynamicImages.isNotEmpty ? dynamicImages : _defaultBackdrops;
    final currentImage = allImages[_currentIndex % allImages.length];

    if (widget.isCompanion) {
      return _buildCompanionCard(context, s, currentImage, upcoming);
    }
    if (widget.isCompactPair) {
      return _buildCompactPairCard(context, s, currentImage);
    }

    return _buildHorizontalBanner(context, s, currentImage);
  }

  /// Side-by-side (left-right) Bento card for Mobile below the Hero Carousel.
  Widget _buildCompactPairCard(
    BuildContext context,
    dynamic s,
    String currentImage,
  ) {
    final cardHeight = widget.height ?? 138.0;
    final openLabel = s.language.isHindi
        ? 'खोलें'
        : (s.isIndonesian ? 'Buka' : 'Open');

    return TvFocusable(
      focusedScale: 1.02,
      borderRadius: BorderRadius.circular(CinevaTokens.radiusCard),
      onTap: () => context.push('/calendar'),
      child: Container(
        height: cardHeight,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(CinevaTokens.radiusCard),
          color: AppColors.surface,
          border: Border.all(
            color: AppColors.hairline,
            width: 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 600),
                transitionBuilder: (child, animation) =>
                    FadeTransition(opacity: animation, child: child),
                child: CachedNetworkImage(
                  key: ValueKey<String>(currentImage),
                  imageUrl: ApiConstants.imageUrl(
                    currentImage,
                    size: ApiConstants.backdropMedium,
                  ),
                  fit: BoxFit.cover,
                  alignment: Alignment.centerRight,
                  width: double.infinity,
                  height: double.infinity,
                ),
              ),
            ),
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.background.withValues(alpha: 0.88),
                    AppColors.background.withValues(alpha: 0.84),
                    AppColors.chromeRail.withValues(alpha: 0.96),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(CinevaTokens.s12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Iconsax.calendar_tick,
                        color: AppColors.textSecondary,
                        size: 18,
                      ),
                    ],
                  ),
                  const SizedBox(height: CinevaTokens.s8),
                  Text(
                    s.calendarBannerTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Expanded(
                    child: Text(
                      s.calendarBannerSubtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                        height: 1.3,
                      ),
                    ),
                  ),
                  const SizedBox(height: CinevaTokens.s8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(
                        CinevaTokens.radiusControl - 2,
                      ),
                      border: Border.all(
                        color: AppColors.borderFocused,
                        width: 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          openLabel,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(width: CinevaTokens.s4),
                        Icon(
                          Icons.arrow_forward_rounded,
                          color: AppColors.textSecondary,
                          size: 14,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Vertical companion card designed for Windows Desktop & Android TV (placed beside Hero Carousel)
  Widget _buildCompanionCard(
    BuildContext context,
    dynamic s,
    String currentImage,
    List<dynamic> upcoming,
  ) {
    final isTv = ref.watch(isTvProvider);
    final isWide = isWideScreenLayout(context, isTv: isTv);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final isCompact = screenWidth < 360;
    final cardHeight = widget.height ??
        (isWide ? (screenHeight < 650 ? 400.0 : 490.0) : (isCompact ? 375.0 : 430.0));
    final horizontalPad = screenWidth < 960 ? 16.0 : 20.0;
    final isStackedCompanion = cardHeight < 300;
    final isTightCompanion = cardHeight < 215;

    // Curate upcoming highlights for the live preview widget
    final previewItems = isStackedCompanion
        ? const <dynamic>[]
        : upcoming.take(2).toList();

    return TvFocusable(
      focusedScale: 1.02,
      borderRadius: BorderRadius.circular(CinevaTokens.radiusPanel),
      onTap: () => context.push('/calendar'),
      child: Container(
        height: cardHeight,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(CinevaTokens.radiusPanel),
          color: AppColors.surface,
          border: Border.all(
            color: AppColors.hairline,
            width: 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // ── Rotating High-Res Cinematic Backdrop Artwork ──
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 600),
                transitionBuilder: (child, animation) =>
                    FadeTransition(opacity: animation, child: child),
                child: CachedNetworkImage(
                  key: ValueKey<String>(currentImage),
                  imageUrl: ApiConstants.imageUrl(
                    currentImage,
                    size: ApiConstants.backdropMedium,
                  ),
                  fit: BoxFit.cover,
                  alignment: Alignment.center,
                  width: double.infinity,
                  height: double.infinity,
                ),
              ),
            ),

            // ── Quiet Matte Graphite Scrim ──
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.background.withValues(alpha: 0.88),
                    AppColors.background.withValues(alpha: 0.78),
                    AppColors.chromeRail.withValues(alpha: 0.96),
                  ],
                  stops: const [0.0, 0.45, 1.0],
                ),
              ),
            ),

            // ── Card Foreground Content ──
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: horizontalPad,
                vertical: isTightCompanion ? CinevaTokens.s12 : CinevaTokens.s16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        s.tr('Jadwal rilis', 'Release schedule', 'रिलीज़ शेड्यूल'),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textSecondary,
                          letterSpacing: 0,
                        ),
                      ),
                      const Spacer(),
                      Icon(
                        Iconsax.calendar_tick,
                        color: AppColors.textMuted,
                        size: 18,
                      ),
                    ],
                  ),

                  SizedBox(height: isTightCompanion ? CinevaTokens.s8 : CinevaTokens.s12),

                  // Main Heading
                  Text(
                    s.calendarBannerTitle,
                    maxLines: isStackedCompanion ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: isTightCompanion ? 15 : 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                      height: 1.2,
                      letterSpacing: -0.1,
                    ),
                  ),
                  const SizedBox(height: CinevaTokens.s4),

                  // Subtitle
                  Flexible(
                    child: Text(
                      s.calendarBannerSubtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                        color: AppColors.textMuted,
                        height: 1.4,
                      ),
                    ),
                  ),

                  if (!isStackedCompanion) ...[
                    const SizedBox(height: 16),

                    // ── Mini Upcoming Highlights or Feature Chips ──
                    if (previewItems.isNotEmpty) ...[
                      ...previewItems.map((item) {
                        final title = item.title ?? '';
                        final poster = item.posterPath ?? '';
                        final release = (item.releaseDate as String?) ?? '';

                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: AppColors.subtleFill,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.hairline,
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: CachedNetworkImage(
                                  imageUrl: ApiConstants.imageUrl(
                                    poster,
                                    size: ApiConstants.posterSmall,
                                  ),
                                  width: 34,
                                  height: 48,
                                  fit: BoxFit.cover,
                                  errorWidget: (context, error, stackTrace) => Container(
                                    width: 34,
                                    height: 48,
                                    color: AppColors.surfaceVariant,
                                    child: const Icon(Icons.movie, size: 16, color: Colors.white30),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                          decoration: BoxDecoration(
                                            color: AppColors.primary.withValues(alpha: 0.15),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            release.isNotEmpty
                                                ? release
                                                : (s.language.isHindi
                                                      ? 'जल्द'
                                                      : (s.isIndonesian ? 'Segera' : 'Soon')),
                                            style: GoogleFonts.plusJakartaSans(
                                              color: AppColors.primaryLight,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 9.5,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Icon(Icons.star_rounded, color: AppColors.star, size: 12),
                                        const SizedBox(width: 2),
                                        Text(
                                          item.voteAverage.toStringAsFixed(1),
                                          style: TextStyle(
                                            color: AppColors.textSecondary,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ] else ...[
                      _buildFeatureChip(
                        Icons.calendar_month_rounded,
                        s.language.isHindi
                            ? '14 दिनों का प्रसारण शेड्यूल'
                            : (s.isIndonesian ? '14 Hari Jadwal Siaran' : '14-Day Weekly Broadcast'),
                      ),
                      const SizedBox(height: 6),
                      _buildFeatureChip(
                        Icons.movie_filter_rounded,
                        s.language.isHindi
                            ? 'सिनेमा और टीवी रडार'
                            : (s.isIndonesian ? 'Radar Film Bioskop & TV' : 'Theatrical & TV Radar'),
                      ),
                      const SizedBox(height: 6),
                      _buildFeatureChip(
                        Icons.bookmark_add_rounded,
                        s.language.isHindi
                            ? 'वॉचलिस्ट में सहेजें'
                            : (s.isIndonesian ? 'Simpan ke Watchlist' : '1-Tap Watchlist Save'),
                      ),
                    ],
                  ],

                  const Spacer(),

                  // ── Action CTA Button ──
                  Container(
                    width: double.infinity,
                    height: isTightCompanion ? 36 : 40,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                      border: Border.all(
                        color: AppColors.borderFocused,
                        width: 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Iconsax.calendar_1,
                          color: AppColors.textPrimary,
                          size: 16,
                        ),
                        const SizedBox(width: CinevaTokens.s8),
                        Flexible(
                          child: Text(
                            s.language.isHindi
                                ? 'पूरा शेड्यूल देखें'
                                : (s.isIndonesian ? 'Buka Jadwal Lengkap' : 'Explore Full Schedule'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: AppColors.textPrimary,
                              letterSpacing: 0,
                            ),
                          ),
                        ),
                        const SizedBox(width: CinevaTokens.s4),
                        Icon(
                          Icons.arrow_forward_rounded,
                          color: AppColors.textSecondary,
                          size: 14,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeatureChip(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.subtleFill,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: AppColors.hairline,
          width: 0.8,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 14, color: AppColors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: Colors.white.withValues(alpha: 0.9),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Classic full-width horizontal banner for mobile portrait & portrait tablet
  Widget _buildHorizontalBanner(
    BuildContext context,
    dynamic s,
    String currentImage,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: CinevaTokens.s16,
        vertical: CinevaTokens.s8,
      ),
      child: TvFocusable(
        focusedScale: 1.02,
        borderRadius: BorderRadius.circular(CinevaTokens.radiusCard),
        onTap: () => context.push('/calendar'),
        child: Container(
          height: 104,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(CinevaTokens.radiusCard),
            color: AppColors.surface,
            border: Border.all(
              color: AppColors.hairline,
              width: 1.0,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 600),
                  transitionBuilder: (child, animation) =>
                      FadeTransition(opacity: animation, child: child),
                  child: CachedNetworkImage(
                    key: ValueKey<String>(currentImage),
                    imageUrl: ApiConstants.imageUrl(
                      currentImage,
                      size: ApiConstants.backdropMedium,
                    ),
                    fit: BoxFit.cover,
                    alignment: Alignment.centerRight,
                    width: double.infinity,
                    height: double.infinity,
                  ),
                ),
              ),

              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      AppColors.chromeRail.withValues(alpha: 0.96),
                      AppColors.background.withValues(alpha: 0.88),
                      AppColors.background.withValues(alpha: 0.56),
                      AppColors.background.withValues(alpha: 0.24),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.42, 0.65, 0.85, 1.0],
                  ),
                ),
              ),

              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: CinevaTokens.s16,
                  vertical: CinevaTokens.s12,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                        border: Border.all(
                          color: AppColors.hairline,
                          width: 1.0,
                        ),
                      ),
                      child: Center(
                        child: Icon(
                          Iconsax.calendar_tick,
                          color: AppColors.textPrimary,
                          size: 18,
                        ),
                      ),
                    ),
                    const SizedBox(width: CinevaTokens.s12),

                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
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
                                s.calendarTitle,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.textSecondary,
                                  letterSpacing: 0,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),

                          Text(
                            s.calendarBannerTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 2),

                          Text(
                            s.calendarBannerSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w400,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(width: CinevaTokens.s12),

                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: CinevaTokens.s12,
                        vertical: CinevaTokens.s8,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                        border: Border.all(
                          color: AppColors.borderFocused,
                          width: 1.0,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            s.isIndonesian ? 'Buka' : 'Open',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(width: CinevaTokens.s4),
                          Icon(
                            Icons.arrow_forward_rounded,
                            color: AppColors.textPrimary,
                            size: 14,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
