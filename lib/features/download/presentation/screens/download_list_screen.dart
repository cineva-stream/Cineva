import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/platform/edge_to_edge.dart';
import '../../../../core/constants/api_constants.dart';
import '../../domain/models/download_item.dart';
import '../providers/download_provider.dart';
import '../../data/repositories/download_repository.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../../core/platform/device_form_factor.dart';
import '../../../../core/platform/screen_wakelock_service.dart';
import '../../../../shared/widgets/tv_focusable.dart';
import '../widgets/offline_poster_grid_cards.dart';
import 'offline_series_detail_screen.dart';

/// Screen displaying movies and TV series currently downloading and finished.
/// Supports YouTube-style in-app offline playback and Season-based TV Series management.
class DownloadListScreen extends ConsumerStatefulWidget {
  const DownloadListScreen({super.key});

  @override
  ConsumerState<DownloadListScreen> createState() => _DownloadListScreenState();
}

class _DownloadListScreenState extends ConsumerState<DownloadListScreen> {
  int _selectedTab = 0; // 0 = Sedang Diunduh, 1 = Selesai
  int _completedFilter = 0; // 0 = Semua, 1 = Film, 2 = Serial TV

  @override
  void dispose() {
    unawaited(
      ScreenWakeLockService.release(ScreenWakeLockService.holderDownloadScreen),
    );
    super.dispose();
  }

  String _formatBytes(int b) {
    if (b >= 1073741824) return '${(b / 1073741824).toStringAsFixed(2)} GB';
    if (b >= 1048576) return '${(b / 1048576).toStringAsFixed(1)} MB';
    if (b >= 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
    return '$b B';
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final allDownloads = ref.watch(downloadManagerProvider);
    final hasActiveDownload = allDownloads.any(
      (i) =>
          i.status == DownloadStatus.downloading ||
          i.status == DownloadStatus.finalizing ||
          i.status == DownloadStatus.resolving,
    );
    unawaited(
      ScreenWakeLockService.setHolderActive(
        ScreenWakeLockService.holderDownloadScreen,
        hasActiveDownload,
      ),
    );
    final inProgress = allDownloads.where((i) => !i.isCompleted).toList();
    final completed = allDownloads.where((i) => i.isCompleted).toList();
    final repo = ref.watch(downloadRepositoryProvider);
    final totalUsedBytes = repo.getTotalDownloadedBytes();

    final completedMovies = completed.where((i) => i.isMovie).toList();
    final completedTv = completed.where((i) => i.isTv).toList();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/');
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.background,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: IconButton(
            onPressed: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/');
              }
            },
            icon: Icon(Icons.arrow_back_rounded, color: AppColors.textPrimary, size: 20),
          ),
          title: Text(
            s.downloadTitle,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              letterSpacing: -0.3,
            ),
          ),
          actions: [
            Container(
              margin: const EdgeInsets.only(right: 16),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.surfaceVariant,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.surfaceElevated),
              ),
              child: Row(
                children: [
                  Icon(Iconsax.folder_favorite, size: 14, color: AppColors.primary),
                  const SizedBox(width: 6),
                  Text(
                    _formatBytes(totalUsedBytes),
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            // Modern Minimalist Underline Tabs
            Container(
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: AppColors.surfaceElevated.withValues(alpha: 0.8),
                    width: 1.0,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _TabButton(
                      label: s.downloadTabInProgress,
                      count: inProgress.length,
                      isSelected: _selectedTab == 0,
                      onTap: () => setState(() => _selectedTab = 0),
                    ),
                  ),
                  Expanded(
                    child: _TabButton(
                      label: s.downloadTabCompleted,
                      count: completed.length,
                      isSelected: _selectedTab == 1,
                      onTap: () => setState(() => _selectedTab = 1),
                    ),
                  ),
                ],
              ),
            ),

            // Content Body
            Expanded(
              child: _selectedTab == 0
                  ? _buildInProgressList(inProgress)
                  : _buildCompletedView(
                      allCompleted: completed,
                      movies: completedMovies,
                      tvList: completedTv,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInProgressList(List<DownloadItem> items) {
    final s = ref.watch(appStringsProvider);
    if (items.isEmpty) {
      return _buildEmptyState(
        icon: Icons.download_rounded,
        title: s.isIndonesian ? 'Tidak Ada Unduhan Aktif' : 'No Active Downloads',
        description: s.isIndonesian ? 'Pilih Film atau Serial TV favorit Anda lalu tekan tombol Unduh.' : 'Select a movie or TV show and tap Download.',
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final gridCols = adaptiveHorizontalCardGridColumns(
          constraints.maxWidth,
          isTv: gIsTv,
        );
        if (gridCols >= 2) {
          return GridView.builder(
            padding: EdgeInsets.fromLTRB(
              20,
              8,
              20,
              CinevaEdgeToEdge.scrollBottomPadding(context),
            ),
            physics: const BouncingScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: gridCols,
              mainAxisExtent: 144,
              crossAxisSpacing: 14,
              mainAxisSpacing: 12,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) => _InProgressCard(item: items[index]),
          );
        }
        return ListView.separated(
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            CinevaEdgeToEdge.scrollBottomPadding(context),
          ),
          physics: const BouncingScrollPhysics(),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            final item = items[index];
            return _InProgressCard(item: item);
          },
        );
      },
    );
  }

  Widget _buildCompletedView({
    required List<DownloadItem> allCompleted,
    required List<DownloadItem> movies,
    required List<DownloadItem> tvList,
  }) {
    final s = ref.watch(appStringsProvider);
    if (allCompleted.isEmpty) {
      return _buildEmptyState(
        icon: Iconsax.video_tick,
        title: s.isIndonesian ? 'Belum Ada Konten Tersimpan' : 'No Saved Content Yet',
        description: s.isIndonesian
            ? 'Semua Film & Serial TV yang diunduh akan tersimpan di sini dan siap ditonton kapan saja tanpa internet.'
            : 'All downloaded movies and shows will be stored here ready for offline viewing.',
      );
    }

    // Group TV Series by tmdbId or Title
    final tvSeriesMap = <String, List<DownloadItem>>{};
    for (final item in tvList) {
      final key = item.tmdbId > 0 ? '${item.tmdbId}' : item.title;
      tvSeriesMap.putIfAbsent(key, () => []).add(item);
    }

    return Column(
      children: [
        // Filter Chips: Semua, Film, Serial TV
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              _buildFilterChip(
                label: s.homeAllCategory,
                count: allCompleted.length,
                isSelected: _completedFilter == 0,
                onTap: () => setState(() => _completedFilter = 0),
              ),
              const SizedBox(width: 8),
              _buildFilterChip(
                label: s.searchTabMovies,
                count: movies.length,
                isSelected: _completedFilter == 1,
                onTap: () => setState(() => _completedFilter = 1),
              ),
              const SizedBox(width: 8),
              _buildFilterChip(
                label: s.searchTabTv,
                count: tvSeriesMap.length,
                isSelected: _completedFilter == 2,
                onTap: () => setState(() => _completedFilter = 2),
              ),
            ],
          ),
        ),

        // Scrollable Modern 2:3 Poster Grid (Offline Home Browsing Experience)
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final posterCols = width >= 1120
                  ? 6
                  : width >= 880
                      ? 5
                      : width >= 660
                          ? 4
                          : width >= 440
                              ? 3
                              : 2;

              // Build unified browsing catalog entries based on selected filter
              final showMovies = _completedFilter == 0 || _completedFilter == 1;
              final showTv = _completedFilter == 0 || _completedFilter == 2;

              final catalogEntries = <OfflineCatalogEntry>[
                if (showMovies)
                  ...movies.map((m) => OfflineCatalogEntry.movie(m)),
                if (showTv)
                  ...tvSeriesMap.entries.map(
                    (e) => OfflineCatalogEntry.series(
                      seriesKey: e.key,
                      episodes: e.value,
                    ),
                  ),
              ];

              if (catalogEntries.isEmpty) {
                return _buildEmptyState(
                  icon: Iconsax.video_tick,
                  title: s.tr(
                    'Tidak Ada Konten di Kategori Ini',
                    'No Content in This Category',
                    'à¤‡à¤¸ à¤¶à¥à¤°à¥‡à¤£à¥€ à¤®à¥‡à¤‚ à¤•à¥‹à¤ˆ à¤¸à¤¾à¤®à¤—à¥à¤°à¥€ à¤¨à¤¹à¥€à¤‚',
                  ),
                  description: s.tr(
                    'Coba pilih filter lain untuk melihat unduhan tersimpan.',
                    'Try switching filters to view other saved downloads.',
                    'à¤…à¤¨à¥à¤¯ à¤¸à¤¹à¥‡à¤œà¥‡ à¤—à¤ à¤¡à¤¾à¤‰à¤¨à¤²à¥‹à¤¡ à¤¦à¥‡à¤–à¤¨à¥‡ à¤•à¥‡ à¤²à¤¿à¤ à¤«à¤¼à¤¿à¤²à¥à¤Ÿà¤° à¤¬à¤¦à¤²à¥‡à¤‚à¥¤',
                  ),
                );
              }

              return GridView.builder(
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  CinevaEdgeToEdge.scrollBottomPadding(context, extra: 20),
                ),
                physics: const BouncingScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: posterCols,
                  childAspectRatio: 0.56,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 16,
                ),
                itemCount: catalogEntries.length,
                itemBuilder: (context, idx) {
                  final entry = catalogEntries[idx];
                  if (entry.movie != null) {
                    return OfflineMoviePosterCard(
                      item: entry.movie!,
                      onPlay: () => _playOfflineMovie(context, entry.movie!),
                      onShowActions: () =>
                          _showOfflineMovieActionSheet(context, entry.movie!),
                    );
                  }
                  return OfflineSeriesPosterCard(
                    seriesKey: entry.seriesKey!,
                    episodes: entry.episodes!,
                    formatBytes: _formatBytes,
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => OfflineSeriesDetailScreen(
                            seriesKey: entry.seriesKey!,
                            seriesTitle: entry.episodes!.first.title,
                          ),
                        ),
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  void _playOfflineMovie(BuildContext context, DownloadItem item) {
    context.push(
      '/player',
      extra: {
        'title': item.title,
        'mediaType': item.mediaType,
        'tmdbId': item.tmdbId,
        'posterPath': item.posterPath,
        'backdropPath': item.backdropPath,
        'localVideoPath': item.videoPath,
        'localSubtitlePath': item.subtitlePath,
        'magnetLink': '',
      },
    );
  }

  void _showOfflineMovieActionSheet(BuildContext context, DownloadItem item) {
    final s = ref.read(appStringsProvider);
    final notifier = ref.read(downloadManagerProvider.notifier);

    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: AppColors.surface,
      barrierColor: Colors.black.withValues(
        alpha: AppColors.isLight ? 0.38 : 0.72,
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.hairline,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${item.resolution} • ${item.formattedTotalSize}${item.subtitlePath != null ? ' • SUB ${item.selectedSubtitleLang.toUpperCase()}' : ''}',
                style: GoogleFonts.jetBrainsMono(
                  color: AppColors.textSecondary,
                  fontSize: 11.5,
                ),
              ),
              const SizedBox(height: 16),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.play_arrow_rounded,
                  color: AppColors.primary,
                ),
                title: Text(
                  s.tr('Putar Offline', 'Play Offline', 'ऑफ़लाइन चलाएं'),
                  style: GoogleFonts.plusJakartaSans(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _playOfflineMovie(context, item);
                },
              ),
              Divider(color: AppColors.hairline, height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Iconsax.trash, color: Colors.redAccent),
                title: Text(
                  s.dialogDelete,
                  style: GoogleFonts.plusJakartaSans(
                    color: Colors.redAccent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  notifier.deleteDownload(item.id);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required int count,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return TvFocusable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : AppColors.surfaceVariant,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppColors.primary : AppColors.surfaceElevated,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? Colors.black : AppColors.textSecondary,
              ),
            ),
            if (count > 0) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: isSelected
                      ? Colors.black.withValues(alpha: 0.15)
                      : AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: isSelected ? Colors.black : AppColors.primary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String description,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: AppColors.surfaceVariant,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.surfaceElevated),
              ),
              child: Icon(icon, color: AppColors.primary, size: 40),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              description,
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                color: AppColors.textSecondary,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
// TAB BUTTON
// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

class _TabButton extends StatelessWidget {
  final String label;
  final int count;
  final bool isSelected;
  final VoidCallback onTap;

  const _TabButton({
    required this.label,
    required this.count,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      scaleOnFocus: 1.0,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: isSelected ? AppColors.primary : Colors.transparent,
              width: 2.5,
            ),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? AppColors.primary : AppColors.textSecondary,
              ),
            ),
            if (count > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.primary.withValues(alpha: 0.18)
                      : AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: isSelected ? AppColors.primary : AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
// IN PROGRESS CARD
// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

class _InProgressCard extends ConsumerWidget {
  final DownloadItem item;
  const _InProgressCard({required this.item});

  String _localizeSpeed(String raw, AppStrings s) {
    if (s.isIndonesian) return raw;
    if (raw.startsWith('Menyatukan segmen video')) {
      return raw.replaceFirst(
        'Menyatukan segmen video',
        s.tr('Menyatukan segmen video', 'Merging video segments', 'à¤µà¥€à¤¡à¤¿à¤¯à¥‹ à¤¸à¥‡à¤—à¤®à¥‡à¤‚à¤Ÿ à¤œà¥‹à¤¡à¤¼à¥‡ à¤œà¤¾ à¤°à¤¹à¥‡ à¤¹à¥ˆà¤‚'),
      );
    }
    if (raw.startsWith('Menyatukan segmen audio')) {
      return raw.replaceFirst(
        'Menyatukan segmen audio',
        s.tr('Menyatukan segmen audio', 'Merging audio segments', 'à¤‘à¤¡à¤¿à¤¯à¥‹ à¤¸à¥‡à¤—à¤®à¥‡à¤‚à¤Ÿ à¤œà¥‹à¤¡à¤¼à¥‡ à¤œà¤¾ à¤°à¤¹à¥‡ à¤¹à¥ˆà¤‚'),
      );
    }
    if (raw.startsWith('Menyatukan segmen media')) {
      return raw.replaceFirst(
        'Menyatukan segmen media',
        s.tr('Menyatukan segmen media', 'Merging media segments', 'à¤®à¥€à¤¡à¤¿à¤¯à¤¾ à¤¸à¥‡à¤—à¤®à¥‡à¤‚à¤Ÿ à¤œà¥‹à¤¡à¤¼à¥‡ à¤œà¤¾ à¤°à¤¹à¥‡ à¤¹à¥ˆà¤‚'),
      );
    }
    if (raw.startsWith('Menyatukan segmen')) {
      return raw.replaceFirst(
        'Menyatukan segmen',
        s.tr('Menyatukan segmen', 'Merging segments', 'à¤¸à¥‡à¤—à¤®à¥‡à¤‚à¤Ÿ à¤œà¥‹à¤¡à¤¼à¥‡ à¤œà¤¾ à¤°à¤¹à¥‡ à¤¹à¥ˆà¤‚'),
      );
    }
    if (raw.startsWith('Mengoptimalkan format MP4')) {
      return raw.replaceFirst(
        'Mengoptimalkan format MP4',
        s.tr('Mengoptimalkan format MP4', 'Optimizing MP4 container', 'MP4 à¤«à¤¼à¥‰à¤°à¥à¤®à¥‡à¤Ÿ à¤‘à¤ªà¥à¤Ÿà¤¿à¤®à¤¾à¤‡à¤œà¤¼ à¤•à¤¿à¤¯à¤¾ à¤œà¤¾ à¤°à¤¹à¤¾ à¤¹à¥ˆ'),
      );
    }
    switch (raw) {
      case 'Selesai':
        return s.tr('Selesai', 'Completed', 'à¤ªà¥‚à¤°à¥à¤£');
      case 'Dijeda':
        return s.tr('Dijeda', 'Paused', 'à¤°à¥‹à¤•à¤¾ à¤—à¤¯à¤¾');
      case 'Gagal':
        return s.tr('Gagal', 'Failed', 'à¤µà¤¿à¤«à¤²');
      case 'Melanjutkan...':
        return s.tr('Melanjutkan...', 'Resuming...', 'à¤œà¤¾à¤°à¥€ à¤•à¤¿à¤¯à¤¾ à¤œà¤¾ à¤°à¤¹à¤¾ à¤¹à¥ˆ...');
      case 'Dalam antrean...':
        return s.tr('Dalam antrean...', 'In queue...', 'à¤•à¤¤à¤¾à¤° à¤®à¥‡à¤‚...');
      case 'Beralih ke server cadangan...':
        return s.tr(
          'Beralih ke server cadangan...',
          'Switching to backup server...',
          'à¤¬à¥ˆà¤•à¤…à¤ª à¤¸à¤°à¥à¤µà¤° à¤ªà¤° à¤¸à¥à¤µà¤¿à¤š à¤•à¤¿à¤¯à¤¾ à¤œà¤¾ à¤°à¤¹à¤¾ à¤¹à¥ˆ...',
        );
      case 'Menyelesaikan unduhan...':
      case 'Menyelesaikan berkas...':
        return s.tr('Menyelesaikan unduhan...', 'Finalizing package...', 'à¤¡à¤¾à¤‰à¤¨à¤²à¥‹à¤¡ à¤ªà¥‚à¤°à¥à¤£ à¤•à¤¿à¤¯à¤¾ à¤œà¤¾ à¤°à¤¹à¤¾ à¤¹à¥ˆ...');
      case 'Menyiapkan berkas offline...':
        return s.tr('Menyiapkan berkas offline...', 'Preparing offline package...', 'à¤‘à¤«à¤¼à¤²à¤¾à¤‡à¤¨ à¤ªà¥ˆà¤•à¥‡à¤œ à¤¤à¥ˆà¤¯à¤¾à¤° à¤•à¤¿à¤¯à¤¾ à¤œà¤¾ à¤°à¤¹à¤¾ à¤¹à¥ˆ...');
      case 'Mengoptimalkan format MP4...':
        return s.tr('Mengoptimalkan format MP4...', 'Optimizing MP4 container...', 'MP4 à¤«à¤¼à¥‰à¤°à¥à¤®à¥‡à¤Ÿ à¤‘à¤ªà¥à¤Ÿà¤¿à¤®à¤¾à¤‡à¤œà¤¼ à¤•à¤¿à¤¯à¤¾ à¤œà¤¾ à¤°à¤¹à¤¾ à¤¹à¥ˆ...');
      case 'Memvalidasi video...':
        return s.tr('Memvalidasi video...', 'Validating video...', 'à¤µà¥€à¤¡à¤¿à¤¯à¥‹ à¤¸à¤¤à¥à¤¯à¤¾à¤ªà¤¿à¤¤ à¤•à¤¿à¤¯à¤¾ à¤œà¤¾ à¤°à¤¹à¤¾ à¤¹à¥ˆ...');
      default:
        return raw;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appStringsProvider);
    final notifier = ref.read(downloadManagerProvider.notifier);
    final percent = (item.progress * 100).toInt();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceVariant,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: item.isFinalizing
              ? AppColors.primary.withValues(alpha: 0.45)
              : AppColors.surfaceElevated,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Poster Thumbnail
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: CachedNetworkImage(
                  imageUrl: ApiConstants.imageUrl(item.posterPath, size: ApiConstants.posterSmall),
                  width: 54,
                  height: 76,
                  fit: BoxFit.cover,
                  errorWidget: (_, _, _) => Container(
                    width: 54,
                    height: 76,
                    color: AppColors.surface,
                    child: Icon(Icons.movie, color: AppColors.textMuted),
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // Title and details
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.isTv
                          ? 'S${item.seasonNumber} E${item.episodeNumber}${item.episodeTitle != null ? ' • ${item.episodeTitle}' : ''}'
                          : '${item.releaseYear} • ${item.resolution}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        if (item.isFinalizing) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: AppColors.primary.withValues(alpha: 0.5),
                                width: 0.8,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 8,
                                  height: 8,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.5,
                                    valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  s.downloadStatusFinalizing,
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.primary,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: item.isFinalizing
                                  ? AppColors.surfaceElevated
                                  : AppColors.primary.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              _localizeSpeed(item.speed, s),
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        if (!item.isFinalizing) ...[
                          const SizedBox(width: 8),
                          Text(
                            '${item.formattedDownloadedSize} / ${item.formattedTotalSize}',
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 10,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (item.isFinalizing) ...[
                      const SizedBox(height: 4),
                      Text(
                        s.downloadFinalizingHint,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10,
                          color: AppColors.textSecondary,
                          height: 1.25,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),

              // Cancel button
              IconButton(
                onPressed: () => notifier.cancelDownload(item.id),
                icon: Icon(Icons.close_rounded, size: 20, color: AppColors.textMuted),
                tooltip: s.dialogCancel,
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Progress Bar with Percentage
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: item.progress.clamp(0.0, 1.0),
                    backgroundColor: AppColors.surfaceElevated,
                    valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
                    minHeight: 5,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '$percent%',
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
