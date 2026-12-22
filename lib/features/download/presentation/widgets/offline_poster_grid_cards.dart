import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../shared/widgets/tv_focusable.dart';
import '../../data/services/offline_artwork_cache_service.dart';
import '../../domain/models/download_item.dart';

/// Unified catalog item for the offline 2:3 Poster Grid in DownloadListScreen.
class OfflineCatalogEntry {
  final DownloadItem? movie;
  final String? seriesKey;
  final List<DownloadItem>? episodes;

  const OfflineCatalogEntry.movie(DownloadItem item)
      : movie = item,
        seriesKey = null,
        episodes = null;

  const OfflineCatalogEntry.series({
    required String this.seriesKey,
    required List<DownloadItem> this.episodes,
  }) : movie = null;
}

/// Home-browsing-style 2:3 Movie poster card for offline saved films.
class OfflineMoviePosterCard extends StatelessWidget {
  final DownloadItem item;
  final VoidCallback onPlay;
  final VoidCallback onShowActions;

  const OfflineMoviePosterCard({
    super.key,
    required this.item,
    required this.onPlay,
    required this.onShowActions,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      onTap: onPlay,
      borderRadius: BorderRadius.circular(14),
      child: GestureDetector(
        onLongPress: onShowActions,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    OfflineAwareArtworkImage(
                      localPath: item.localPosterPath ?? item.localBackdropPath,
                      remoteTmdbPath: item.posterPath ?? item.backdropPath,
                      remoteSize: ApiConstants.posterMedium,
                    ),
                    // Subtle bottom gradient for badge contrast
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withValues(
                                alpha: AppColors.isLight ? 0.05 : 0.2,
                              ),
                              Colors.transparent,
                              Colors.black.withValues(
                                alpha: AppColors.isLight ? 0.55 : 0.78,
                              ),
                            ],
                            stops: const [0.0, 0.45, 1.0],
                          ),
                        ),
                      ),
                    ),
                    // Top-left resolution badge
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          item.resolution,
                          style: GoogleFonts.jetBrainsMono(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    // Top-right quick actions button
                    Positioned(
                      top: 4,
                      right: 4,
                      child: Material(
                        color: Colors.black.withValues(alpha: 0.55),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: onShowActions,
                          child: const Padding(
                            padding: EdgeInsets.all(5),
                            child: Icon(
                              Icons.more_vert_rounded,
                              size: 15,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Bottom size + play indicator
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 8,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.formattedTotalSize,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.jetBrainsMono(
                                color: Colors.white.withValues(alpha: 0.9),
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 17,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                color: AppColors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              item.releaseYear.isNotEmpty
                  ? '${item.releaseYear}${item.subtitlePath != null ? ' • SUB ${item.selectedSubtitleLang.toUpperCase()}' : ''}'
                  : (item.subtitlePath != null
                      ? 'SUB ${item.selectedSubtitleLang.toUpperCase()}'
                      : 'Offline'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                color: AppColors.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Home-browsing-style 2:3 TV Series poster card opening [OfflineSeriesDetailScreen].
class OfflineSeriesPosterCard extends StatelessWidget {
  final String seriesKey;
  final List<DownloadItem> episodes;
  final String Function(int) formatBytes;
  final VoidCallback onTap;

  const OfflineSeriesPosterCard({
    super.key,
    required this.seriesKey,
    required this.episodes,
    required this.formatBytes,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rep = episodes.first;
    final seasons = episodes.map((e) => e.seasonNumber ?? 1).toSet();
    final totalBytes = episodes.fold<int>(
      0,
      (sum, e) => sum + (e.totalBytes > 0 ? e.totalBytes : e.estimatedSizeBytes),
    );
    final localPoster = episodes
        .map((e) => e.localPosterPath)
        .firstWhere((p) => p != null && p.isNotEmpty, orElse: () => null);
    final seasonSummary = '${seasons.length} Season • ${episodes.length} Episode';

    return TvFocusable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  OfflineAwareArtworkImage(
                    localPath: localPoster ?? rep.localBackdropPath,
                    remoteTmdbPath: rep.posterPath ?? rep.backdropPath,
                    remoteSize: ApiConstants.posterMedium,
                    fallbackIcon: Iconsax.monitor,
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(
                              alpha: AppColors.isLight ? 0.05 : 0.2,
                            ),
                            Colors.transparent,
                            Colors.black.withValues(
                              alpha: AppColors.isLight ? 0.55 : 0.8,
                            ),
                          ],
                          stops: const [0.0, 0.45, 1.0],
                        ),
                      ),
                    ),
                  ),
                  // Top-left episode count pill
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${episodes.length} Ep',
                        style: GoogleFonts.jetBrainsMono(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  // Bottom total size + chevron
                  Positioned(
                    left: 8,
                    right: 8,
                    bottom: 8,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            formatBytes(totalBytes),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.jetBrainsMono(
                              color: Colors.white.withValues(alpha: 0.9),
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: Colors.white.withValues(alpha: 0.9),
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            rep.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              color: AppColors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            seasonSummary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              color: AppColors.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
