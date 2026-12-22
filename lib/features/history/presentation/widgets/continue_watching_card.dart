import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../../core/platform/device_form_factor.dart';
import '../../../../shared/widgets/tv_focusable.dart';
import '../../data/models/watch_history_item.dart';
import '../../data/repositories/watch_history_repository.dart';

/// Modern card for in-progress media in "Lanjutkan Menonton" horizontal list.
class ContinueWatchingCard extends ConsumerWidget {
  final WatchHistoryItem item;

  const ContinueWatchingCard({
    super.key,
    required this.item,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appStringsProvider);
    final imagePath = item.backdropPath ?? item.posterPath;
    final imageUrl = imagePath != null ? 'https://image.tmdb.org/t/p/w780$imagePath' : null;

    return Container(
      width: 220,
      margin: const EdgeInsets.only(right: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── Thumbnail Container with Play Overlay & Progress Bar ──
          TvFocusable(
            focusedScale: 1.04,
            borderRadius: BorderRadius.circular(14),
            onTap: () async {
              await context.push('/player', extra: {
                'title': item.title,
                'episodeTitle': item.episodeTitle,
                'imdbId': item.imdbId,
                'season': item.season,
                'episode': item.episode,
                'tmdbId': item.id,
                'mediaType': item.mediaType,
                'posterPath': item.posterPath,
                'backdropPath': item.backdropPath,
                'initialPositionMs': item.positionMs,
                'magnetLink': '',
              });
              await restoreSystemUiAndOrientations(isTv: ref.read(isTvProvider));
            },
            onLongPress: () {
              ref.read(watchHistoryProvider.notifier).removeItem(item.key);
            },
            child: Container(
              height: 125,
              decoration: BoxDecoration(
                color: AppColors.surfaceVariant,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.hairline,
                  width: 0.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: AppColors.isLight ? 0.12 : 0.35,
                    ),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Background Image
                    if (imageUrl != null)
                      CachedNetworkImage(
                        imageUrl: imageUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 440,
                        placeholder: (_, _) => Container(
                          color: AppColors.surfaceVariant,
                          child: Center(
                            child: Icon(Icons.movie_rounded, color: AppColors.textMuted, size: 28),
                          ),
                        ),
                        errorWidget: (_, _, _) => Container(
                          color: AppColors.surfaceVariant,
                          child: Center(
                            child: Icon(Icons.broken_image_rounded, color: AppColors.textMuted, size: 28),
                          ),
                        ),
                      )
                    else
                      Container(
                        color: AppColors.surfaceElevated,
                        child: Center(
                          child: Icon(Icons.movie_rounded, color: AppColors.textMuted, size: 32),
                        ),
                      ),

                    // Ambient gradient overlay (subtle in light mode so thumbnails stay bright)
                    Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(
                              alpha: AppColors.isLight ? 0.04 : 0.2,
                            ),
                            Colors.black.withValues(
                              alpha: AppColors.isLight ? 0.24 : 0.65,
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Central Play Button Halo
                    Center(
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.9),
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.primary.withValues(alpha: 0.45),
                              blurRadius: 10,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.black,
                          size: 24,
                        ),
                      ),
                    ),

                    // Top Media Type / Episode Badge
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: AppColors.hairline,
                            width: 0.6,
                          ),
                        ),
                        child: Text(
                          item.mediaType == 'tv'
                              ? (item.season != null
                                  ? 'S${item.season}:E${item.episode}'
                                  : s.tr('SERIAL TV', 'TV SERIES', 'टीवी सीरीज़'))
                              : s.tr('FILM', 'MOVIE', 'फ़िल्म'),
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ),

                    // Top Right Close / Dismiss Option
                    Positioned(
                      top: 6,
                      right: 6,
                      child: GestureDetector(
                        onTap: () {
                          ref.read(watchHistoryProvider.notifier).removeItem(item.key);
                        },
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: Colors.white70,
                          ),
                        ),
                      ),
                    ),

                    // Bottom Progress Bar
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        height: 3.5,
                        color: AppColors.borderFocused,
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: item.progress,
                          child: Container(
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(height: 8),

          // ── Title & Progress Details ──
          Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              color: AppColors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Icon(Icons.timer_outlined, size: 12, color: AppColors.primary),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  item.localizedProgressSubtitle(
                    isIndonesian: s.isIndonesian,
                    language: s.language,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Text(
                '${item.progressPercent}%',
                style: GoogleFonts.plusJakartaSans(
                  color: AppColors.primary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
