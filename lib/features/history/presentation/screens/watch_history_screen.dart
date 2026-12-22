import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/cineva_tokens.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../../core/platform/device_form_factor.dart';
import '../../../../core/platform/edge_to_edge.dart';
import '../../../../shared/widgets/tv_focusable.dart';
import '../../data/models/watch_history_item.dart';
import '../../data/repositories/watch_history_repository.dart';

/// Full screen displaying user watch history with filters and quick playback resume.
class WatchHistoryScreen extends ConsumerStatefulWidget {
  const WatchHistoryScreen({super.key});

  @override
  ConsumerState<WatchHistoryScreen> createState() => _WatchHistoryScreenState();
}

class _WatchHistoryScreenState extends ConsumerState<WatchHistoryScreen> {
  String _activeFilter = 'all'; // 'all', 'in_progress', 'completed'

  String _formatDate(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);

    if (diff.inDays == 0) {
      return 'Hari ini, ${DateFormat('HH:mm').format(dt)}';
    } else if (diff.inDays == 1) {
      return 'Kemarin, ${DateFormat('HH:mm').format(dt)}';
    } else if (diff.inDays < 7) {
      return '${diff.inDays} hari yang lalu';
    }
    return DateFormat('d MMM yyyy').format(dt);
  }

  void _confirmClearAll() {
    final s = ref.read(appStringsProvider);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          s.historyClearConfirmTitle,
          style: GoogleFonts.plusJakartaSans(color: AppColors.textPrimary, fontWeight: FontWeight.w700),
        ),
        content: Text(
          s.historyClearConfirmDesc,
          style: GoogleFonts.plusJakartaSans(color: AppColors.textSecondary, fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.dialogCancel, style: GoogleFonts.plusJakartaSans(color: AppColors.textMuted)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await ref.read(watchHistoryProvider.notifier).clearAll();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    backgroundColor: AppColors.surfaceElevated,
                    content: Row(
                      children: [
                        Icon(Icons.check_circle_rounded, color: AppColors.success, size: 20),
                        const SizedBox(width: 10),
                        Text(
                          s.historyClearedSuccess,
                          style: GoogleFonts.plusJakartaSans(color: AppColors.textPrimary, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Text(s.searchClearAll),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final allHistory = ref.watch(watchHistoryProvider);

    final filteredList = allHistory.where((item) {
      if (_activeFilter == 'in_progress') return item.isInProgress;
      if (_activeFilter == 'completed') return item.isCompleted;
      return true;
    }).toList();

    final inProgressCount = allHistory.where((item) => item.isInProgress).length;
    final completedCount = allHistory.where((item) => item.isCompleted).length;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // ── Top App Bar (Quiet Typographic Header, Zero Glowing Accent Bar) ──
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: CinevaTokens.s16,
                vertical: CinevaTokens.s12,
              ),
              child: Row(
                children: [
                  Text(
                    s.historyTitle,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const Spacer(),
                  if (allHistory.isNotEmpty)
                    IconButton(
                      onPressed: _confirmClearAll,
                      icon: Icon(
                        Iconsax.trash,
                        color: AppColors.textMuted,
                        size: 18,
                      ),
                      tooltip: s.searchClearAll,
                    ),
                ],
              ),
            ),

            // ── Filter Chips ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  _buildFilterChip('all', '${s.historyFilterAll} (${allHistory.length})'),
                  const SizedBox(width: 8),
                  _buildFilterChip('in_progress', '${s.historyFilterInProgress} ($inProgressCount)'),
                  const SizedBox(width: 8),
                  _buildFilterChip('completed', '${s.historyFilterCompleted} ($completedCount)'),
                ],
              ),
            ),

            const SizedBox(height: 8),

            // ── History List/Grid or Empty State ──
            Expanded(
              child: filteredList.isEmpty
                  ? _buildEmptyState(s)
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final gridCols = adaptiveHorizontalCardGridColumns(
                          constraints.maxWidth,
                          isTv: gIsTv,
                        );
                        final isWide = isWideScreenLayout(context, isTv: gIsTv);
                        final bottomPad =
                            CinevaEdgeToEdge.shellScrollBottomPadding(
                              context,
                              hasBottomNav: !isWide,
                            );
                        if (gridCols >= 2) {
                          return GridView.builder(
                            physics: const BouncingScrollPhysics(),
                            padding: EdgeInsets.fromLTRB(
                              20,
                              8,
                              20,
                              bottomPad,
                            ),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: gridCols,
                                  mainAxisExtent: 108,
                                  crossAxisSpacing: 14,
                                  mainAxisSpacing: 12,
                                ),
                            itemCount: filteredList.length,
                            itemBuilder: (context, index) {
                              final item = filteredList[index];
                              return _buildHistoryTile(
                                item,
                                s,
                                isGridCard: true,
                              );
                            },
                          );
                        }
                        return ListView.builder(
                          physics: const BouncingScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(0, 8, 0, bottomPad),
                          itemCount: filteredList.length,
                          itemBuilder: (context, index) {
                            final item = filteredList[index];
                            return _buildHistoryTile(
                              item,
                              s,
                              isGridCard: false,
                            );
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChip(String key, String label) {
    final isSelected = _activeFilter == key;
    return TvFocusable(
      onTap: () => setState(() => _activeFilter = key),
      borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
      child: Container(
        height: 36,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: CinevaTokens.s12),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primaryActionBg : AppColors.surface,
          borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
          border: Border.all(
            color: isSelected ? AppColors.primaryActionBg : AppColors.hairline,
            width: 1.0,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            color: isSelected
                ? AppColors.primaryActionFg
                : AppColors.textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w500,
            fontFeatures: CinevaTokens.tabularFigures,
          ),
        ),
      ),
    );
  }

  Widget _buildHistoryTile(
    WatchHistoryItem item,
    dynamic s, {
    bool isGridCard = false,
  }) {
    final imagePath = item.backdropPath ?? item.posterPath;
    final imageUrl = imagePath != null
        ? 'https://image.tmdb.org/t/p/w780$imagePath'
        : null;

    return TvFocusable(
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
        await restoreSystemUiAndOrientations(isTv: gIsTv);
      },
      borderRadius: BorderRadius.circular(isGridCard ? 14 : 0),
      scaleOnFocus: isGridCard ? 1.02 : 1.0,
      child: Container(
        decoration: BoxDecoration(
          color: isGridCard
              ? AppColors.surface.withValues(alpha: 0.75)
              : Colors.transparent,
          borderRadius: isGridCard ? BorderRadius.circular(14) : null,
          border: isGridCard
              ? Border.all(
                  color: AppColors.hairline,
                  width: 1,
                )
              : Border(
                  bottom: BorderSide(
                    color: AppColors.hairline,
                    width: 0.8,
                  ),
                ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
                // ── Thumbnail with Progress Bar ──
                SizedBox(
                  width: 120,
                  height: 72,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (imageUrl != null)
                          CachedNetworkImage(
                            imageUrl: imageUrl,
                            fit: BoxFit.cover,
                            memCacheWidth: 240,
                            placeholder: (_, _) => Container(color: AppColors.surfaceVariant),
                            errorWidget: (_, _, _) => Container(
                              color: AppColors.surfaceVariant,
                              child: Icon(Icons.movie_rounded, color: AppColors.textMuted),
                            ),
                          )
                        else
                          Container(
                            color: AppColors.surfaceVariant,
                            child: Icon(Icons.movie_rounded, color: AppColors.textMuted),
                          ),

                        // Subtle vignette (minimal in light mode so thumbnails stay bright)
                        Container(
                          color: Colors.black.withValues(
                            alpha: AppColors.isLight ? 0.08 : 0.35,
                          ),
                        ),

                        // Mini Play Halo
                        Center(
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.9),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.play_arrow_rounded, color: Colors.black, size: 18),
                          ),
                        ),

                        // Bottom Progress Bar
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            height: 3,
                            color: AppColors.borderFocused,
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: item.progress,
                              child: Container(color: AppColors.primary),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(width: 14),

                // ── Info Details ──
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          color: AppColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      if (item.episodeTitle != null) ...[
                        Text(
                          item.episodeTitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            color: AppColors.primary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                      ],
                      Row(
                        children: [
                          Icon(
                            item.isCompleted ? Icons.check_circle_rounded : Icons.schedule_rounded,
                            size: 13,
                            color: item.isCompleted ? AppColors.success : AppColors.primary,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              item.isCompleted ? s.historyCompletedBadge : item.positionTimestamp,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                color: item.isCompleted ? AppColors.success : AppColors.textSecondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _formatDate(item.lastWatchedAt),
                        style: GoogleFonts.plusJakartaSans(
                          color: AppColors.textMuted,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Delete Button ──
                IconButton(
                  onPressed: () {
                    ref.read(watchHistoryProvider.notifier).removeItem(item.key);
                  },
                  icon: Icon(Icons.close_rounded, size: 18, color: AppColors.textMuted),
                  tooltip: s.historyDeleteTooltip,
                ),
              ],
            ),
          ),
        );
  }

  Widget _buildEmptyState(dynamic s) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppColors.surface,
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.hairline,
                  width: 1,
                ),
              ),
              child: Icon(Iconsax.clock, color: AppColors.primary, size: 32),
            ),
            const SizedBox(height: 18),
            Text(
              s.historyEmptyTitle,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              s.historyEmptyDesc,
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                color: AppColors.textSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 22),
            ElevatedButton.icon(
              onPressed: () => context.go('/'),
              icon: const Icon(Icons.play_arrow_rounded, color: Colors.black, size: 20),
              label: Text(
                s.historyExplore,
                style: GoogleFonts.plusJakartaSans(color: Colors.black, fontWeight: FontWeight.w700, fontSize: 13),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
