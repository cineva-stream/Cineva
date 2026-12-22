import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/platform/edge_to_edge.dart';
import '../../data/services/offline_artwork_cache_service.dart';
import '../../domain/models/download_item.dart';
import '../providers/download_provider.dart';

/// Dedicated 100%-offline TV Series detail screen opened when tapping a downloaded
/// TV Series poster card in [DownloadListScreen].
///
/// Works completely without network calls: renders cached local backdrop/poster/still
/// imagery, groups episodes by season, supports instant offline playback, and lets
/// users delete individual episodes or the entire downloaded series.
class OfflineSeriesDetailScreen extends ConsumerStatefulWidget {
  final String seriesKey;
  final String seriesTitle;

  const OfflineSeriesDetailScreen({
    super.key,
    required this.seriesKey,
    required this.seriesTitle,
  });

  @override
  ConsumerState<OfflineSeriesDetailScreen> createState() =>
      _OfflineSeriesDetailScreenState();
}

class _OfflineSeriesDetailScreenState
    extends ConsumerState<OfflineSeriesDetailScreen> {
  int? _selectedSeason;

  String _formatBytes(int b) {
    if (b >= 1073741824) return '${(b / 1073741824).toStringAsFixed(2)} GB';
    if (b >= 1048576) return '${(b / 1048576).toStringAsFixed(1)} MB';
    if (b >= 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
    return '$b B';
  }

  void _playEpisode(BuildContext context, DownloadItem item) {
    context.push(
      '/player',
      extra: {
        'title': item.title,
        'episodeTitle': item.episodeTitle,
        'mediaType': item.mediaType,
        'season': item.seasonNumber,
        'episode': item.episodeNumber,
        'tmdbId': item.tmdbId,
        'posterPath': item.posterPath,
        'backdropPath': item.backdropPath,
        'localVideoPath': item.videoPath,
        'localSubtitlePath': item.subtitlePath,
        'magnetLink': '',
      },
    );
  }

  Future<void> _confirmDeleteEpisode(
    BuildContext context,
    DownloadItem item,
    AppStrings s,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceVariant,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          s.tr('Hapus Episode?', 'Delete Episode?', 'एपिसोड हटाएं?'),
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          s.tr(
            'S${item.seasonNumber ?? 1} E${item.episodeNumber ?? 1} (${item.title}) akan dihapus dari penyimpanan offline.',
            'S${item.seasonNumber ?? 1} E${item.episodeNumber ?? 1} (${item.title}) will be deleted from offline storage.',
            'S${item.seasonNumber ?? 1} E${item.episodeNumber ?? 1} (${item.title}) ऑफ़लाइन स्टोरेज से हटा दिया जाएगा।',
          ),
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textSecondary,
            fontSize: 13,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              s.dialogCancel,
              style: TextStyle(color: AppColors.textMuted),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            child: Text(
              s.dialogDelete,
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(downloadManagerProvider.notifier).deleteDownload(item.id);
    }
  }

  Future<void> _confirmDeleteEntireSeries(
    BuildContext context,
    List<DownloadItem> episodes,
    AppStrings s,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceVariant,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          s.tr('Hapus Semua Episode?', 'Delete Entire Series?', 'पूरी सीरीज़ हटाएं?'),
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          s.tr(
            'Seluruh ${episodes.length} episode "${widget.seriesTitle}" akan dihapus dari perangkat.',
            'All ${episodes.length} episodes of "${widget.seriesTitle}" will be removed from this device.',
            '"${widget.seriesTitle}" के सभी ${episodes.length} एपिसोड हटा दिए जाएंगे।',
          ),
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textSecondary,
            fontSize: 13,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              s.dialogCancel,
              style: TextStyle(color: AppColors.textMuted),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            child: Text(
              s.dialogDelete,
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      final notifier = ref.read(downloadManagerProvider.notifier);
      for (final ep in episodes) {
        await notifier.deleteDownload(ep.id);
      }
      if (context.mounted) Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final allDownloads = ref.watch(downloadManagerProvider);

    final episodes = allDownloads.where((item) {
      if (!item.isCompleted || !item.isTv) return false;
      final key = item.tmdbId > 0 ? '${item.tmdbId}' : item.title;
      return key == widget.seriesKey;
    }).toList();

    if (episodes.isEmpty) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.background,
          elevation: 0,
          leading: IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: Icon(Icons.arrow_back_rounded, color: AppColors.textPrimary),
          ),
          title: Text(
            widget.seriesTitle,
            style: GoogleFonts.plusJakartaSans(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 18,
            ),
          ),
        ),
        body: Center(
          child: Text(
            s.tr(
              'Tidak ada episode tersimpan.',
              'No downloaded episodes left.',
              'कोई सहेजा गया एपिसोड नहीं है।',
            ),
            style: GoogleFonts.plusJakartaSans(
              color: AppColors.textSecondary,
              fontSize: 14,
            ),
          ),
        ),
      );
    }

    // Group by Season
    final seasonMap = <int, List<DownloadItem>>{};
    for (final ep in episodes) {
      final sn = ep.seasonNumber ?? 1;
      seasonMap.putIfAbsent(sn, () => []).add(ep);
    }
    final seasons = seasonMap.keys.toList()..sort();
    for (final list in seasonMap.values) {
      list.sort(
        (a, b) => (a.episodeNumber ?? 0).compareTo(b.episodeNumber ?? 0),
      );
    }

    final activeSeason =
        (_selectedSeason != null && seasons.contains(_selectedSeason))
            ? _selectedSeason!
            : seasons.first;
    final activeEpisodes = seasonMap[activeSeason] ?? const [];

    final rep = episodes.first;
    final localBackdrop = episodes
        .map((e) => e.localBackdropPath)
        .firstWhere((p) => p != null && p.isNotEmpty, orElse: () => null);
    final localPoster = episodes
        .map((e) => e.localPosterPath)
        .firstWhere((p) => p != null && p.isNotEmpty, orElse: () => null);
    final totalBytes = episodes.fold<int>(
      0,
      (sum, e) => sum + (e.totalBytes > 0 ? e.totalBytes : e.estimatedSizeBytes),
    );

    return Scaffold(
      backgroundColor: AppColors.background,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          // ── Offline Hero Header ──
          SliverAppBar(
            expandedHeight: 248,
            pinned: true,
            backgroundColor: AppColors.background,
            surfaceTintColor: Colors.transparent,
            leading: IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppColors.isLight
                      ? AppColors.surface.withValues(alpha: 0.92)
                      : Colors.black.withValues(alpha: 0.45),
                  shape: BoxShape.circle,
                  border: AppColors.isLight
                      ? Border.all(color: AppColors.hairline)
                      : null,
                ),
                child: Icon(
                  Icons.arrow_back_rounded,
                  color: AppColors.isLight
                      ? AppColors.textPrimary
                      : Colors.white,
                  size: 19,
                ),
              ),
            ),
            actions: [
              IconButton(
                tooltip: s.tr(
                  'Hapus Semua Episode',
                  'Delete All Episodes',
                  'सभी एपिसोड हटाएं',
                ),
                onPressed: () => _confirmDeleteEntireSeries(context, episodes, s),
                icon: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: AppColors.isLight
                        ? AppColors.surface.withValues(alpha: 0.92)
                        : Colors.black.withValues(alpha: 0.45),
                    shape: BoxShape.circle,
                    border: AppColors.isLight
                        ? Border.all(color: AppColors.hairline)
                        : null,
                  ),
                  child: Icon(
                    Iconsax.trash,
                    color: AppColors.isLight
                        ? AppColors.textPrimary
                        : Colors.white70,
                    size: 18,
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                    child: OfflineAwareArtworkImage(
                      localPath: localBackdrop ?? localPoster,
                      remoteTmdbPath: rep.backdropPath ?? rep.posterPath,
                      remoteSize: ApiConstants.backdropMedium,
                      fit: BoxFit.cover,
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          AppColors.background.withValues(alpha: 0.35),
                          AppColors.background.withValues(alpha: 0.85),
                          AppColors.background,
                        ],
                        stops: const [0.0, 0.72, 1.0],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 20,
                    right: 20,
                    bottom: 16,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(
                            width: 86,
                            height: 126,
                            child: OfflineAwareArtworkImage(
                              localPath: localPoster,
                              remoteTmdbPath: rep.posterPath,
                              remoteSize: ApiConstants.posterMedium,
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  s.tr('OFFLINE', 'OFFLINE', 'ऑफ़लाइन'),
                                  style: GoogleFonts.jetBrainsMono(
                                    color: AppColors.primary,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                rep.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  color: AppColors.textPrimary,
                                  fontSize: 21,
                                  height: 1.15,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${seasons.length} Season • ${episodes.length} Episode • ${_formatBytes(totalBytes)}',
                                style: GoogleFonts.plusJakartaSans(
                                  color: AppColors.textSecondary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 12),
                              if (activeEpisodes.isNotEmpty)
                                SizedBox(
                                  height: 36,
                                  child: ElevatedButton.icon(
                                    onPressed: () => _playEpisode(
                                      context,
                                      activeEpisodes.first,
                                    ),
                                    icon: const Icon(
                                      Icons.play_arrow_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      s.tr(
                                        'Putar S$activeSeason E${activeEpisodes.first.episodeNumber ?? 1}',
                                        'Play S$activeSeason E${activeEpisodes.first.episodeNumber ?? 1}',
                                        'S$activeSeason E${activeEpisodes.first.episodeNumber ?? 1} चलाएं',
                                      ),
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primary,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                  ),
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

          // ── Season Selector (Dropdown + Clean Header when > 1 Season) ──
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
              child: Row(
                children: [
                  Text(
                    seasons.length > 1
                        ? s.tr('Pilih Season:', 'Select Season:', 'सीज़न चुनें:')
                        : 'Season $activeSeason',
                    style: GoogleFonts.plusJakartaSans(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (seasons.length > 1)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppColors.hairline,
                        ),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          value: activeSeason,
                          dropdownColor: AppColors.surface,
                          iconEnabledColor: AppColors.primary,
                          style: GoogleFonts.plusJakartaSans(
                            color: AppColors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                          items: seasons
                              .map(
                                (sn) => DropdownMenuItem<int>(
                                  value: sn,
                                  child: Text(
                                    'Season $sn (${seasonMap[sn]?.length ?? 0} Ep)',
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setState(() => _selectedSeason = val);
                            }
                          },
                        ),
                      ),
                    ),
                  const Spacer(),
                  Text(
                    '${activeEpisodes.length} Ep',
                    style: GoogleFonts.jetBrainsMono(
                      color: AppColors.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ── Downloaded Episodes List ──
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              20,
              0,
              20,
              CinevaEdgeToEdge.scrollBottomPadding(context, extra: 28),
            ),
            sliver: SliverList.separated(
              itemCount: activeEpisodes.length,
              separatorBuilder: (_, _) => Divider(
                color: AppColors.subtleFill,
                height: 18,
              ),
              itemBuilder: (context, idx) {
                final ep = activeEpisodes[idx];
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _playEpisode(context, ep),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        // Episode still thumbnail
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 112,
                            height: 64,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                OfflineAwareArtworkImage(
                                  localPath: ep.localStillPath ??
                                      ep.localBackdropPath ??
                                      ep.localPosterPath,
                                  remoteTmdbPath: ep.episodeStillPath ??
                                      ep.backdropPath ??
                                      ep.posterPath,
                                  remoteSize: ApiConstants.backdropSmall,
                                ),
                                ColoredBox(
                                  color: Colors.black.withValues(alpha: 0.25),
                                ),
                                const Center(
                                  child: Icon(
                                    Icons.play_circle_fill_rounded,
                                    color: Colors.white,
                                    size: 28,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'E${ep.episodeNumber ?? (idx + 1)}${ep.episodeTitle != null && ep.episodeTitle!.isNotEmpty ? ' • ${ep.episodeTitle}' : ''}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  color: AppColors.textPrimary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  height: 1.25,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    '${ep.resolution} • ${ep.formattedTotalSize}',
                                    style: GoogleFonts.jetBrainsMono(
                                      color: AppColors.textSecondary,
                                      fontSize: 11,
                                    ),
                                  ),
                                  if (ep.subtitlePath != null)
                                    Text(
                                      '• SUB ${ep.selectedSubtitleLang.toUpperCase()}',
                                      style: GoogleFonts.jetBrainsMono(
                                        color: AppColors.primary,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: s.tr('Hapus Episode', 'Delete Episode', 'एपिसोड हटाएं'),
                          onPressed: () => _confirmDeleteEpisode(context, ep, s),
                          icon: Icon(
                            Iconsax.trash,
                            size: 17,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
