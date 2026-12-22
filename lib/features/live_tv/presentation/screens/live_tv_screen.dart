import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/cineva_tokens.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../../core/platform/device_form_factor.dart';
import '../../../../core/platform/edge_to_edge.dart';
import '../../../../shared/widgets/tv_focusable.dart';
import '../../data/datasources/live_tv_channels_data.dart';
import '../../data/services/live_football_match_service.dart';
import '../../domain/entities/live_tv_channel.dart';
import '../providers/live_tv_providers.dart';
import '../widgets/live_football_match_modal.dart';

/// TV Live Channel Catalog Screen.
///
/// Provides a spacious, full-page channel exploration experience:
/// - Instant channel browsing with zero player overhead
/// - Instant search and horizontal category chips
/// - Tapping any channel opens [LiveTvPlayerScreen] with a smooth horizontal slide transition
class LiveTvScreen extends ConsumerStatefulWidget {
  const LiveTvScreen({super.key});

  @override
  ConsumerState<LiveTvScreen> createState() => _LiveTvScreenState();
}

class _LiveTvScreenState extends ConsumerState<LiveTvScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      if (mounted) {
        ref.read(liveTvIsPlayingProvider.notifier).state = false;
        ref.read(liveTvFullscreenProvider.notifier).state = false;
      }
      if (!Platform.environment.containsKey('FLUTTER_TEST')) {
        try {
          final matches = await ref.read(liveFootballMatchesProvider.future);
          if (!mounted || matches.isEmpty) return;
          if (LiveFootballMatchService.hasUnseenLiveMatches(matches)) {
            LiveFootballMatchService.markMatchesAsShown(matches);
            await LiveFootballMatchModal.show(
              context,
              matches: matches,
              onWatchChannel: _onChannelSelected,
            );
          }
        } catch (_) {}
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onChannelSelected(LiveTvChannel channel) async {
    ref.read(liveTvIsPlayingProvider.notifier).state = true;
    await context.push('/live-tv/player', extra: channel);
    if (mounted) {
      ref.read(liveTvIsPlayingProvider.notifier).state = false;
      ref.read(liveTvFullscreenProvider.notifier).state = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final selectedCategory = ref.watch(liveTvCategoryProvider);
    final channels = ref.watch(filteredLiveTvChannelsProvider);
    final favorites = ref.watch(liveTvFavoritesProvider);
    final favoritesNotifier = ref.read(liveTvFavoritesProvider.notifier);
    final isWide = isWideScreenLayout(context, isTv: ref.watch(isTvProvider));
    final bottomPadding = CinevaEdgeToEdge.shellScrollBottomPadding(
      context,
      hasBottomNav: !isWide,
    );

    final categories = [...LiveTvChannelsData.categories, 'Favorit'];

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Top Header (Quiet Screening Room Typography + Single Live Signature Dot) ──
            Padding(
              padding: const EdgeInsets.fromLTRB(
                CinevaTokens.s16,
                CinevaTokens.s16,
                CinevaTokens.s16,
                CinevaTokens.s4,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.liveTvTitle,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 24,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: CinevaTokens.s4),
                        Row(
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: AppColors.error,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: CinevaTokens.s8),
                            Text(
                              '${channels.length} ${s.liveTvChannelsCount}',
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 12,
                                color: AppColors.textMuted,
                                fontWeight: FontWeight.w400,
                                fontFeatures: CinevaTokens.tabularFigures,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // ── Search Bar (10px Control Radius, Raised Graphite) ──
            Padding(
              padding: const EdgeInsets.fromLTRB(
                CinevaTokens.s16,
                CinevaTokens.s12,
                CinevaTokens.s16,
                CinevaTokens.s8,
              ),
              child: Container(
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                  border: Border.all(
                    color: AppColors.hairline,
                  ),
                ),
                child: TextField(
                  controller: _searchController,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    color: AppColors.textPrimary,
                  ),
                  onChanged: (val) {
                    ref.read(liveTvSearchQueryProvider.notifier).state = val;
                  },
                  decoration: InputDecoration(
                    filled: false,
                    hintText: s.liveTvSearchHint,
                    hintStyle: GoogleFonts.plusJakartaSans(
                      fontSize: 14,
                      color: AppColors.textMuted,
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: AppColors.textMuted,
                      size: 18,
                    ),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: Icon(
                              Icons.clear_rounded,
                              color: AppColors.textMuted,
                              size: 16,
                            ),
                            onPressed: () {
                              _searchController.clear();
                              ref
                                      .read(liveTvSearchQueryProvider.notifier)
                                      .state =
                                  '';
                              setState(() {});
                            },
                          )
                        : null,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
            ),

            // ── Category Filter Chips (10px Control Radius, High-Contrast Off-White Selection) ──
            SizedBox(
              height: 36,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: CinevaTokens.s16),
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                itemCount: categories.length,
                separatorBuilder: (_, _) => const SizedBox(width: CinevaTokens.s8),
                itemBuilder: (context, index) {
                  final cat = categories[index];
                  final isSelected = cat == selectedCategory;
                  return TvFocusable(
                    onTap: () {
                      ref.read(liveTvCategoryProvider.notifier).state = cat;
                    },
                    borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                    scaleOnFocus: 1.02,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: CinevaTokens.s12,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppColors.primaryActionBg
                            : AppColors.surface,
                        borderRadius: BorderRadius.circular(
                          CinevaTokens.radiusControl,
                        ),
                        border: Border.all(
                          color: isSelected
                              ? AppColors.primaryActionBg
                              : AppColors.hairline,
                          width: 1.0,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        s.liveTvCategoryLabel(cat),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: isSelected
                              ? AppColors.primaryActionFg
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            const SizedBox(height: 10),

            // ── Live Football Match Quick Banner (When a match is currently in progress) ──
            if (!Platform.environment.containsKey('FLUTTER_TEST'))
              ref
                  .watch(liveFootballMatchesProvider)
                  .maybeWhen(
                    data: (liveMatches) {
                      if (liveMatches.isEmpty) return const SizedBox.shrink();
                      final topMatch = liveMatches.first;
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: InkWell(
                          onTap: () => LiveFootballMatchModal.show(
                            context,
                            matches: liveMatches,
                            onWatchChannel: _onChannelSelected,
                          ),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: AppColors.primary.withValues(
                                  alpha: 0.45,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                    color: Colors.redAccent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${s.footballLiveBannerTitle} • ${topMatch.competitionName} (${topMatch.broadcastingChannelNames})',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.plusJakartaSans(
                                          color: AppColors.primary,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        topMatch.homeScore != '-' &&
                                                topMatch.awayScore != '-'
                                            ? '${s.localizeFootballLabel(topMatch.homeTeamName)} ${topMatch.homeScore} - ${topMatch.awayScore} ${s.localizeFootballLabel(topMatch.awayTeamName)} (${topMatch.statusDetail})'
                                            : '${s.localizeFootballLabel(topMatch.homeTeamName)} vs ${s.localizeFootballLabel(topMatch.awayTeamName)} (${topMatch.statusDetail})',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.plusJakartaSans(
                                          color: AppColors.textPrimary,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.primary,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    s.footballLiveWatchNowBtn,
                                    style: GoogleFonts.plusJakartaSans(
                                      color: Colors.black,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                    orElse: () => const SizedBox.shrink(),
                  ),

            // ── Channel Grid / List View ──
            Expanded(
              child: channels.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.tv_off_rounded,
                            size: 48,
                            color: AppColors.textMuted,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            s.liveTvNoChannels,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final isTv = ref.watch(isTvProvider);
                        final availableWidth = constraints.maxWidth;
                        final gridCols = adaptiveHorizontalCardGridColumns(
                          availableWidth,
                          isTv: isTv,
                        );

                        if (gridCols >= 2) {
                          return GridView.builder(
                            physics: const BouncingScrollPhysics(),
                            padding: EdgeInsets.fromLTRB(
                              16,
                              6,
                              16,
                              bottomPadding,
                            ),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: gridCols,
                                  mainAxisExtent: 82,
                                  crossAxisSpacing: 14,
                                  mainAxisSpacing: 12,
                                ),
                            itemCount: channels.length,
                            itemBuilder: (context, index) {
                              final channel = channels[index];
                              final isFavorite = favorites.contains(channel.id);
                              return _buildChannelItem(
                                channel: channel,
                                isFavorite: isFavorite,
                                favoritesNotifier: favoritesNotifier,
                                s: s,
                                isCardStyle: true,
                              );
                            },
                          );
                        }

                        return ListView.builder(
                          physics: const BouncingScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(0, 4, 0, bottomPadding),
                          itemCount: channels.length,
                          itemBuilder: (context, index) {
                            final channel = channels[index];
                            final isFavorite = favorites.contains(channel.id);
                            return _buildChannelItem(
                              channel: channel,
                              isFavorite: isFavorite,
                              favoritesNotifier: favoritesNotifier,
                              s: s,
                              isCardStyle: false,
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

  Widget _buildChannelItem({
    required LiveTvChannel channel,
    required bool isFavorite,
    required dynamic favoritesNotifier,
    required dynamic s,
    required bool isCardStyle,
  }) {
    return TvFocusable(
      onTap: () => _onChannelSelected(channel),
      onLongPress: () => favoritesNotifier.toggleFavorite(channel.id),
      borderRadius: BorderRadius.circular(isCardStyle ? 14 : 8),
      scaleOnFocus: 1.02,
      child: Container(
        decoration: BoxDecoration(
          color: isCardStyle ? AppColors.surface : Colors.transparent,
          borderRadius: isCardStyle ? BorderRadius.circular(14) : null,
          border: isCardStyle
              ? Border.all(
                  color: AppColors.hairline,
                  width: 0.8,
                )
              : Border(
                  bottom: BorderSide(
                    color: AppColors.hairline,
                    width: 0.8,
                  ),
                ),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: isCardStyle ? 14 : 16,
          vertical: 12,
        ),
        child: Row(
          children: [
            // Logo
            SizedBox(
              width: 44,
              height: 44,
              child: channel.logoUrl != null && channel.logoUrl!.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: channel.logoUrl!,
                      httpHeaders: const {
                        'User-Agent':
                            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36',
                      },
                      fit: BoxFit.contain,
                      errorWidget: (_, _, _) => Icon(
                        Icons.tv_rounded,
                        color: AppColors.textSecondary,
                        size: 24,
                      ),
                    )
                  : Icon(
                      Icons.tv_rounded,
                      color: AppColors.textSecondary,
                      size: 24,
                    ),
            ),
            const SizedBox(width: 14),

            // Name and Category
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    channel.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    s.liveTvCategoryLabel(channel.category),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),

            // Favorite Button
            IconButton(
              onPressed: () {
                favoritesNotifier.toggleFavorite(channel.id);
              },
              icon: Icon(
                isFavorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                color: isFavorite ? Colors.redAccent : AppColors.textMuted,
                size: 20,
              ),
              tooltip: isFavorite
                  ? s.liveTvRemoveFavorite
                  : s.liveTvAddFavorite,
            ),

            // Play icon pill
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.4),
                  width: 0.8,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.play_arrow_rounded,
                    color: AppColors.primary,
                    size: 16,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    s.liveTvWatchShortBtn,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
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
}
