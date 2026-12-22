import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/cineva_tokens.dart';
import '../../../../core/constants/content_preference.dart';
import '../../../../core/constants/genre_constants.dart';
import '../../../../shared/widgets/shimmer_loading.dart';
import '../../../../shared/widgets/app_error_widget.dart';
import '../providers/home_providers.dart';
import '../widgets/movie_carousel.dart';
import '../widgets/movie_card.dart';
import '../widgets/section_header.dart';
import '../../domain/entities/movie.dart';
import '../../domain/entities/tv_series.dart';
import '../../../history/presentation/widgets/continue_watching_section.dart';
import '../widgets/because_you_watched_section.dart';
import '../../../download/presentation/providers/download_provider.dart';
import '../widgets/genre_selection_bottom_sheet.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../profile/presentation/providers/profile_provider.dart';
import '../../../profile/presentation/widgets/avatar_display.dart';
import '../../../calendar/presentation/widgets/watchlist_release_banner.dart';
import '../../../updater/presentation/widgets/in_app_update_banner.dart';
import '../../../sync/presentation/widgets/handoff_top_capsule.dart';
import '../../../watch_party/presentation/widgets/watch_party_join_banner.dart';
import '../widgets/airing_calendar_banner.dart';
import '../../../search/presentation/screens/search_screen.dart';
import '../../../../core/platform/device_form_factor.dart';
import '../../../../core/platform/edge_to_edge.dart';
import '../../../../shared/widgets/tv_focusable.dart';
import '../../../download/presentation/widgets/download_feature_announcement_dialog.dart';
import '../../../live_tv/data/services/live_football_match_service.dart';
import '../../../live_tv/presentation/providers/live_tv_providers.dart';
import '../../../live_tv/presentation/widgets/live_football_match_modal.dart';
import '../../../settings/data/settings_service.dart';
import '../../../story/presentation/widgets/story_home_event_banner.dart';
import '../../../updater/data/legacy_migration_service.dart';

/// Active category filter on the Home Screen.
enum HomeCategoryFilter {
  all('Semua', Icons.grid_view_rounded),
  movies('Film', Icons.movie_outlined),
  tv('Serial TV', Icons.tv_rounded);

  final String label;
  final IconData icon;
  const HomeCategoryFilter(this.label, this.icon);

  String localizedLabel(AppStrings s) {
    switch (this) {
      case HomeCategoryFilter.all:
        return s.homeAllCategory;
      case HomeCategoryFilter.movies:
        return s.tr('Film', 'Movies', 'फ़िल्में');
      case HomeCategoryFilter.tv:
        return s.tr('Serial TV', 'TV Shows', 'टीवी सीरीज़');
    }
  }
}

final homeFilterProvider = StateProvider<HomeCategoryFilter>(
  (ref) => HomeCategoryFilter.all,
);

/// Modern, informative Home Screen inspired by elite streaming platforms (Apple TV+, Netflix, HBO Max).
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (SettingsService.shouldShowDownloadAnnouncement()) {
        Future.delayed(const Duration(milliseconds: 900), () {
          if (!mounted) return;
          DownloadFeatureAnnouncementDialog.show(context);
        });
      }

      // Check if user has a legacy Cineva package that should be migrated / uninstalled
      if (!kIsWeb &&
          Platform.isAndroid &&
          !Platform.environment.containsKey('FLUTTER_TEST')) {
        Future.delayed(const Duration(milliseconds: 1400), () {
          if (!mounted) return;
          LegacyMigrationService.checkAndShow(context);
        });
      }

      // Check for live in-progress football matches and show modal popup if a match has kicked off
      if (!kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST')) {
        Future.delayed(const Duration(milliseconds: 1800), () async {
          if (!mounted) return;
          try {
            final matches = await ref.read(liveFootballMatchesProvider.future);
            if (!mounted || matches.isEmpty) return;
            if (LiveFootballMatchService.hasUnseenLiveMatches(matches)) {
              LiveFootballMatchService.markMatchesAsShown(matches);
              await LiveFootballMatchModal.show(context, matches: matches);
            }
          } catch (_) {}
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Ensure search state is reset when user lands on Beranda
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (ref.read(searchQueryProvider).isNotEmpty) {
        resetSearchState(ref);
      }
    });

    final s = ref.watch(appStringsProvider);
    final isTv = ref.watch(isTvProvider);
    final isWide = isWideScreenLayout(context, isTv: isTv);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final availableWidth = isWide
        ? (screenWidth - (isTv ? 96.0 : 88.0))
        : screenWidth;
    // Tablet, Windows Desktop, and Android TV display Watch Party & Airing Calendar
    // stacked top-to-bottom on the right side of the Hero Carousel.
    final showCompanionSideBySide = isWide;
    final isSuperWide = screenWidth >= 1380;
    final heroCarouselHeight = isWide
        ? (screenWidth < 920 ? 390.0 : (screenHeight < 650 ? 400.0 : 490.0))
        : (screenWidth < 360 || screenHeight < 700 ? 375.0 : 430.0);
    const companionGap = 12.0;
    final watchPartyCompanionHeight =
        ((heroCarouselHeight - companionGap) * 0.46).floorToDouble();
    final calendarCompanionHeight =
        heroCarouselHeight - companionGap - watchPartyCompanionHeight;

    final activeFilter = ref.watch(homeFilterProvider);
    final activeGenre = ref.watch(selectedHomeGenreProvider);
    final pref = ref.watch(contentPreferenceProvider);
    final trending = ref.watch(trendingMoviesProvider);
    final popular = ref.watch(popularMoviesProvider);
    final topRated = ref.watch(topRatedMoviesProvider);
    final upcoming = ref.watch(upcomingMoviesProvider);
    final popularTv = ref.watch(popularTvProvider);
    final animeSection = ref.watch(animeSectionProvider);
    final kDramaSection = ref.watch(kDramaSectionProvider);
    final indonesiaSection = ref.watch(indonesiaSectionProvider);
    final hollywoodSection = ref.watch(hollywoodSectionProvider);
    final bollywoodSection = ref.watch(bollywoodSectionProvider);
    final paginatedMoviesState = ref.watch(paginatedPopularMoviesProvider);
    final paginatedTvState = ref.watch(paginatedPopularTvProvider);

    List<Movie> filterMovies(List<Movie> list) {
      if (activeGenre.id == 'all') return list;
      return list.where((m) => activeGenre.matchesMovie(m)).toList();
    }

    List<TvSeries> filterTv(List<TvSeries> list) {
      if (activeGenre.id == 'all') return list;
      return list.where((t) => activeGenre.matchesTv(t)).toList();
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: (scrollInfo) {
              if (scrollInfo.metrics.pixels >=
                  scrollInfo.metrics.maxScrollExtent - 400) {
                if (activeFilter == HomeCategoryFilter.movies) {
                  ref.read(paginatedPopularMoviesProvider.notifier).loadMore();
                } else if (activeFilter == HomeCategoryFilter.tv) {
                  ref.read(paginatedPopularTvProvider.notifier).loadMore();
                }
              }
              return false;
            },
            child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            // ── Modern Floating / Pinned App Bar ──
            SliverAppBar(
              floating: true,
              pinned: false,
              snap: true,
              backgroundColor: AppColors.background.withValues(alpha: 0.95),
              elevation: 0,
              scrolledUnderElevation: 0,
              titleSpacing: 16,
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Cineva',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.3,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.only(left: 4, top: 6),
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ),
              actions: [
                Consumer(
                  builder: (context, ref, _) {
                    final activeCount = ref.watch(activeDownloadsCountProvider);
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: TvFocusable(
                        focusedScale: 1.08,
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => context.push('/downloads'),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Padding(
                              padding: EdgeInsets.all(8.0),
                              child: Icon(
                                Icons.download_rounded,
                                color: AppColors.textPrimary,
                                size: 22,
                              ),
                            ),
                            if (activeCount > 0)
                              Positioned(
                                top: 6,
                                right: 6,
                                child: Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: AppColors.primary,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                if (!isWide)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: TvFocusable(
                      focusedScale: 1.08,
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => context.go('/watchlist'),
                      child: Padding(
                        padding: EdgeInsets.all(8.0),
                        child: Icon(
                          Icons.bookmark_border_rounded,
                          color: AppColors.textPrimary,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                Consumer(
                  builder: (context, ref, _) {
                    final profile = ref.watch(userProfileProvider);
                    return Padding(
                      padding: const EdgeInsets.only(right: 14, left: 6),
                      child: TvFocusable(
                        focusedScale: 1.08,
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => context.go('/settings'),
                        child: AvatarDisplay(
                          avatarId: profile.avatarId,
                          customAvatarPath: profile.customAvatarPath,
                          size: 32,
                          borderWidth: 1.5,
                          borderColor: AppColors.primary,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),

            // ── Category Filter Pills Row ──
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 12),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      if (pref != ContentPreference.all)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: TvFocusable(
                            focusedScale: 1.05,
                            borderRadius: BorderRadius.circular(20),
                            onTap: () => context.go('/settings'),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(
                                  alpha: 0.15,
                                ),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: AppColors.primary,
                                  width: 1.2,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    pref.icon,
                                    size: 14,
                                    color: AppColors.primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    pref.getLocalizedLabel(
                                      s.isIndonesian,
                                      s.language,
                                    ),
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primaryLight,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ...HomeCategoryFilter.values.map((filter) {
                        final isSelected = activeFilter == filter;
                        return Padding(
                          padding: const EdgeInsets.only(right: CinevaTokens.s8),
                          child: TvFocusable(
                            focusedScale: 1.02,
                            borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                            onTap: () {
                              ref.read(homeFilterProvider.notifier).state =
                                  filter;
                            },
                            child: AnimatedContainer(
                              duration: CinevaTokens.durationFast,
                              curve: CinevaTokens.curve,
                              height: 36,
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
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    filter.icon,
                                    size: 15,
                                    color: isSelected
                                        ? AppColors.primaryActionFg
                                        : AppColors.textMuted,
                                  ),
                                  const SizedBox(width: CinevaTokens.s8),
                                  Text(
                                    filter.localizedLabel(s),
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 13,
                                      fontWeight: isSelected
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: isSelected
                                          ? AppColors.primaryActionFg
                                          : AppColors.textSecondary,
                                      letterSpacing: 0,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),

                      // ── Integrated Genre Filter Chip (Tapping opens Bottom Sheet) ──
                      Builder(
                        builder: (context) {
                          final isGenreActive = activeGenre.id != 'all';
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Padding(
                                padding: EdgeInsets.only(
                                  right: isGenreActive ? CinevaTokens.s4 : CinevaTokens.s8,
                                ),
                                child: TvFocusable(
                                  focusedScale: 1.02,
                                  borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                                  onTap: () =>
                                      GenreSelectionBottomSheet.show(context),
                                  child: AnimatedContainer(
                                    duration: CinevaTokens.durationFast,
                                    curve: CinevaTokens.curve,
                                    height: 36,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: CinevaTokens.s12,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isGenreActive
                                          ? AppColors.primaryActionBg
                                          : AppColors.surface,
                                      borderRadius: BorderRadius.circular(
                                        CinevaTokens.radiusControl,
                                      ),
                                      border: Border.all(
                                        color: isGenreActive
                                            ? AppColors.primaryActionBg
                                            : AppColors.hairline,
                                        width: 1,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          isGenreActive
                                              ? (activeGenre.icon ??
                                                    Icons.tune_rounded)
                                              : Icons.tune_rounded,
                                          size: 15,
                                          color: isGenreActive
                                              ? AppColors.primaryActionFg
                                              : AppColors.textMuted,
                                        ),
                                        const SizedBox(width: CinevaTokens.s8),
                                        Text(
                                          isGenreActive
                                              ? activeGenre.getLocalizedLabel(
                                                  s.isIndonesian,
                                                  s.language,
                                                )
                                              : s.tr('Genre', 'Genre', 'शैली'),
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 13,
                                            fontWeight: isGenreActive
                                                ? FontWeight.w600
                                                : FontWeight.w500,
                                            color: isGenreActive
                                                ? AppColors.primaryActionFg
                                                : AppColors.textSecondary,
                                            letterSpacing: 0,
                                          ),
                                        ),
                                        const SizedBox(width: CinevaTokens.s4),
                                        Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                          size: 16,
                                          color: isGenreActive
                                              ? AppColors.primaryActionFg
                                              : AppColors.textMuted,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (isGenreActive)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: TvFocusable(
                                    focusedScale: 1.08,
                                    borderRadius: BorderRadius.circular(16),
                                    onTap: () {
                                      ref
                                          .read(
                                            selectedHomeGenreProvider.notifier,
                                          )
                                          .state = GenreConstants
                                          .filters
                                          .first;
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.all(7),
                                      decoration: BoxDecoration(
                                        color: AppColors.surfaceVariant,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: AppColors.hairline,
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.close_rounded,
                                        size: 15,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),

            const SliverToBoxAdapter(child: InAppUpdateBanner()),

            const SliverToBoxAdapter(child: HandOffTopCapsule()),

            const SliverToBoxAdapter(child: WatchlistReleaseBanner()),

            // ── Hero Billboard Carousel + Parallel Companion Banners (Tablet/Windows/TV: Right Side Top-Bottom) ──
            if (activeFilter == HomeCategoryFilter.all ||
                activeFilter == HomeCategoryFilter.movies)
              SliverToBoxAdapter(
                child: trending.when(
                  data: (movies) {
                    final filtered = filterMovies(movies);
                    if (filtered.isEmpty) return const SizedBox.shrink();
                    if (showCompanionSideBySide) {
                      return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: isSuperWide ? 72 : 66,
                                  child: MovieCarousel(movies: filtered),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  flex: isSuperWide ? 28 : 34,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      WatchPartyJoinBanner(
                                        isCompanion: true,
                                        height: watchPartyCompanionHeight,
                                      ),
                                      const SizedBox(height: companionGap),
                                      AiringCalendarBanner(
                                        isCompanion: true,
                                        height: calendarCompanionHeight,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          )
                          .animate()
                          .fadeIn(duration: 500.ms)
                          .slideY(begin: 0.04, end: 0, duration: 500.ms);
                    }
                    return Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: isWide ? 16 : 0,
                          ),
                          child: MovieCarousel(movies: filtered),
                        )
                        .animate()
                        .fadeIn(duration: 500.ms)
                        .slideY(begin: 0.04, end: 0, duration: 500.ms);
                  },
                  loading: () {
                    if (showCompanionSideBySide) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: isSuperWide ? 72 : 66,
                              child: const ShimmerHeroCarousel(
                                padding: EdgeInsets.zero,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              flex: isSuperWide ? 28 : 34,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  WatchPartyJoinBanner(
                                    isCompanion: true,
                                    height: watchPartyCompanionHeight,
                                  ),
                                  const SizedBox(height: companionGap),
                                  AiringCalendarBanner(
                                    isCompanion: true,
                                    height: calendarCompanionHeight,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    return const ShimmerHeroCarousel();
                  },
                  error: (e, _) => AppErrorWidget(
                    message: s.language.isHindi
                        ? 'ट्रेंडिंग फ़िल्में लोड करने में विफल'
                        : (s.isIndonesian
                              ? 'Gagal memuat film trending'
                              : 'Failed to load trending movies'),
                    onRetry: () => ref.invalidate(trendingMoviesProvider),
                  ),
                ),
              )
            else if (activeFilter == HomeCategoryFilter.tv)
              SliverToBoxAdapter(
                child: popularTv.when(
                  data: (tvShows) {
                    final filtered = filterTv(tvShows);
                    if (filtered.isEmpty) return const SizedBox.shrink();
                    final adaptedMovies = filtered
                        .map((t) => t.toMovie())
                        .toList();
                    if (showCompanionSideBySide) {
                      return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: isSuperWide ? 72 : 66,
                                  child: MovieCarousel(movies: adaptedMovies),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  flex: isSuperWide ? 28 : 34,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      WatchPartyJoinBanner(
                                        isCompanion: true,
                                        height: watchPartyCompanionHeight,
                                      ),
                                      const SizedBox(height: companionGap),
                                      AiringCalendarBanner(
                                        isCompanion: true,
                                        height: calendarCompanionHeight,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          )
                          .animate()
                          .fadeIn(duration: 500.ms)
                          .slideY(begin: 0.04, end: 0, duration: 500.ms);
                    }
                    return Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: isWide ? 16 : 0,
                          ),
                          child: MovieCarousel(movies: adaptedMovies),
                        )
                        .animate()
                        .fadeIn(duration: 500.ms)
                        .slideY(begin: 0.04, end: 0, duration: 500.ms);
                  },
                  loading: () {
                    if (showCompanionSideBySide) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: isSuperWide ? 72 : 66,
                              child: const ShimmerHeroCarousel(
                                padding: EdgeInsets.zero,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              flex: isSuperWide ? 28 : 34,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  WatchPartyJoinBanner(
                                    isCompanion: true,
                                    height: watchPartyCompanionHeight,
                                  ),
                                  const SizedBox(height: companionGap),
                                  AiringCalendarBanner(
                                    isCompanion: true,
                                    height: calendarCompanionHeight,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    return const ShimmerHeroCarousel();
                  },
                  error: (e, _) => AppErrorWidget(
                    message: s.language.isHindi
                        ? 'लोकप्रिय टीवी सीरीज़ लोड करने में विफल'
                        : (s.isIndonesian
                              ? 'Gagal memuat serial TV populer'
                              : 'Failed to load popular TV series'),
                    onRetry: () => ref.invalidate(popularTvProvider),
                  ),
                ),
              ),

            // ── Mobile Side-by-Side (Left-Right) Watch Party & Airing Calendar Row Below Hero Carousel ──
            if (!showCompanionSideBySide)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: WatchPartyJoinBanner(isCompactPair: true),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: AiringCalendarBanner(isCompactPair: true),
                      ),
                    ],
                  ),
                ),
              ),

            // ── KONDISI 1: TAB "SEMUA" (Layout Dashboard Klasik Lengkap) ──
            if (activeFilter == HomeCategoryFilter.all) ...[
              // SPECIAL CINEVA STORY EVENT BANNER (local calendar + Firebase RTDB override)
              if (activeGenre.id == 'all')
                const SliverToBoxAdapter(child: StoryHomeEventBanner()),

              // CONTINUE WATCHING SECTION
              if (activeGenre.id == 'all')
                const SliverToBoxAdapter(child: ContinueWatchingSection()),

              const SliverToBoxAdapter(child: SizedBox(height: 16)),

              // PERSONALIZED "BECAUSE YOU WATCHED..." SECTION
              const SliverToBoxAdapter(child: BecauseYouWatchedSection()),

              // TOP 10 SECTION (Netflix-style Giant Rank Numbers)
              SliverToBoxAdapter(
                child: _SectionWithHeader<Movie>(
                  title: s.homeTop10,
                  icon: Iconsax.crown,
                  asyncData: popular,
                  filter: filterMovies,
                  onRetry: () => ref.invalidate(popularMoviesProvider),
                  onSeeAll: () => context.push('/catalog/popular_movies'),
                  builder: (movies) => _Top10HorizontalList(movies: movies),
                ),
              ),

              // ANIME SECTION (Latest & Available)
              SliverToBoxAdapter(
                child: _SectionWithHeader<Movie>(
                  title: s.homeSectionAnime,
                  icon: Iconsax.video_play,
                  asyncData: animeSection,
                  filter: filterMovies,
                  onRetry: () => ref.invalidate(animeSectionProvider),
                  onSeeAll: () => context.push('/catalog/anime'),
                  builder: (movies) => _MovieHorizontalList(movies: movies),
                ),
              ),

              // K-DRAMA SECTION (Latest & Available)
              SliverToBoxAdapter(
                child: _SectionWithHeader<Movie>(
                  title: s.homeSectionKDrama,
                  icon: Iconsax.heart,
                  asyncData: kDramaSection,
                  filter: filterMovies,
                  onRetry: () => ref.invalidate(kDramaSectionProvider),
                  onSeeAll: () => context.push('/catalog/kdrama'),
                  builder: (movies) => _MovieHorizontalList(movies: movies),
                ),
              ),

              // INDONESIA SECTION (Latest & Available)
              SliverToBoxAdapter(
                child: _SectionWithHeader<Movie>(
                  title: s.homeSectionIndonesia,
                  icon: Icons.flag_rounded,
                  asyncData: indonesiaSection,
                  filter: filterMovies,
                  onRetry: () => ref.invalidate(indonesiaSectionProvider),
                  onSeeAll: () => context.push('/catalog/indonesia'),
                  builder: (movies) => _MovieHorizontalList(movies: movies),
                ),
              ),

              // HOLLYWOOD SECTION (Latest & Available)
              SliverToBoxAdapter(
                child: _SectionWithHeader<Movie>(
                  title: s.homeSectionHollywood,
                  icon: Iconsax.video,
                  asyncData: hollywoodSection,
                  filter: filterMovies,
                  onRetry: () => ref.invalidate(hollywoodSectionProvider),
                  onSeeAll: () => context.push('/catalog/hollywood'),
                  builder: (movies) => _MovieHorizontalList(movies: movies),
                ),
              ),

              // BOLLYWOOD SECTION (Latest & Available)
              SliverToBoxAdapter(
                child: _SectionWithHeader<Movie>(
                  title: s.homeSectionBollywood,
                  icon: Iconsax.music,
                  asyncData: bollywoodSection,
                  filter: filterMovies,
                  onRetry: () => ref.invalidate(bollywoodSectionProvider),
                  onSeeAll: () => context.push('/catalog/bollywood'),
                  builder: (movies) => _MovieHorizontalList(movies: movies),
                ),
              ),

              // POPULAR MOVIES SECTION
              SliverToBoxAdapter(
                child: _SectionWithHeader<Movie>(
                  title: s.homePopularMovies,
                  icon: Iconsax.trend_up,
                  asyncData: popular,
                  filter: filterMovies,
                  onRetry: () => ref.invalidate(popularMoviesProvider),
                  onSeeAll: () => context.push('/catalog/popular_movies'),
                  builder: (movies) => _MovieHorizontalList(movies: movies),
                ),
              ),

              // POPULAR TV SERIES SECTION
              SliverToBoxAdapter(
                child: _SectionWithHeader<TvSeries>(
                  title: s.homePopularTv,
                  icon: Iconsax.monitor,
                  asyncData: popularTv,
                  filter: filterTv,
                  onRetry: () => ref.invalidate(popularTvProvider),
                  onSeeAll: () => context.push('/catalog/popular_tv'),
                  builder: (tvShows) => _TvHorizontalList(tvShows: tvShows),
                ),
              ),

              // TOP RATED MOVIES SECTION
              SliverToBoxAdapter(
                child: _SectionWithHeader<Movie>(
                  title: s.homeTopRated,
                  icon: Iconsax.star_1,
                  asyncData: topRated,
                  filter: filterMovies,
                  onRetry: () => ref.invalidate(topRatedMoviesProvider),
                  onSeeAll: () => context.push('/catalog/top_rated'),
                  builder: (movies) => _MovieHorizontalList(movies: movies),
                ),
              ),

              // UPCOMING MOVIES SECTION
              SliverToBoxAdapter(
                child: _SectionWithHeader<Movie>(
                  title: s.homeUpcoming,
                  icon: Iconsax.calendar,
                  asyncData: upcoming,
                  filter: filterMovies,
                  onRetry: () => ref.invalidate(upcomingMoviesProvider),
                  onSeeAll: () => context.push('/catalog/upcoming'),
                  builder: (movies) => _MovieHorizontalList(movies: movies),
                ),
              ),
            ],

            // ── KONDISI 2: TAB "FILM" (Grid Responsif SELURUH Film dengan Infinite Scroll) ──
            if (activeFilter == HomeCategoryFilter.movies) ...[
              Builder(
                builder: (context) {
                  final moviesList = filterMovies(paginatedMoviesState.items);
                  final gridCrossAxisCount = adaptivePosterGridColumns(
                    availableWidth,
                    isTv: isTv,
                  );
                  final gridAspectRatio = adaptivePosterGridAspectRatio(
                    availableWidth,
                    isTv: isTv,
                  );
                  final gridSpacing = isWide ? 14.0 : 10.0;

                  return SliverMainAxisGroup(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                          child: Row(
                            children: [
                              Text(
                                s.tr(
                                  'Seluruh Film',
                                  'All Movies',
                                  'सभी फ़िल्में',
                                ),
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              const SizedBox(width: CinevaTokens.s8),
                              Text(
                                '${moviesList.length}${paginatedMoviesState.hasMore ? '+' : ''}',
                                style: GoogleFonts.jetBrainsMono(
                                  color: AppColors.textMuted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  fontFeatures: CinevaTokens.tabularFigures,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (paginatedMoviesState.isLoading && moviesList.isEmpty)
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: _MediaShimmerGrid(),
                          ),
                        )
                      else if (moviesList.isEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 40),
                            child: AppErrorWidget.empty(
                              message: s.tr(
                                'Tidak ada film ditemukan',
                                'No movies found',
                                'कोई फ़िल्म नहीं मिली',
                              ),
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          sliver: SliverGrid(
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: gridCrossAxisCount,
                                  childAspectRatio: gridAspectRatio,
                                  crossAxisSpacing: gridSpacing,
                                  mainAxisSpacing: gridSpacing,
                                ),
                            delegate: SliverChildBuilderDelegate(
                              (context, index) => MovieCard(
                                movie: moviesList[index],
                                isTv: false,
                              ),
                              childCount: moviesList.length,
                            ),
                          ),
                        ),
                      if (paginatedMoviesState.isLoadingMore)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 24),
                            child: Center(
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],

            // ── KONDISI 3: TAB "SERIAL TV" (Grid Responsif SELURUH Serial TV dengan Infinite Scroll) ──
            if (activeFilter == HomeCategoryFilter.tv) ...[
              Builder(
                builder: (context) {
                  final tvList = filterTv(paginatedTvState.items);
                  final gridCrossAxisCount = adaptivePosterGridColumns(
                    availableWidth,
                    isTv: isTv,
                  );
                  final gridAspectRatio = adaptivePosterGridAspectRatio(
                    availableWidth,
                    isTv: isTv,
                  );
                  final gridSpacing = isWide ? 14.0 : 10.0;

                  return SliverMainAxisGroup(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                          child: Row(
                            children: [
                              Text(
                                s.tr(
                                  'Seluruh Serial TV',
                                  'All TV Shows',
                                  'सभी टीवी सीरीज़',
                                ),
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              const SizedBox(width: CinevaTokens.s8),
                              Text(
                                '${tvList.length}${paginatedTvState.hasMore ? '+' : ''}',
                                style: GoogleFonts.jetBrainsMono(
                                  color: AppColors.textMuted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  fontFeatures: CinevaTokens.tabularFigures,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (paginatedTvState.isLoading && tvList.isEmpty)
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: _MediaShimmerGrid(),
                          ),
                        )
                      else if (tvList.isEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 40),
                            child: AppErrorWidget.empty(
                              message: s.tr(
                                'Tidak ada serial TV ditemukan',
                                'No TV shows found',
                                'कोई टीवी सीरीज़ नहीं मिली',
                              ),
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          sliver: SliverGrid(
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: gridCrossAxisCount,
                                  childAspectRatio: gridAspectRatio,
                                  crossAxisSpacing: gridSpacing,
                                  mainAxisSpacing: gridSpacing,
                                ),
                            delegate: SliverChildBuilderDelegate(
                              (context, index) => MovieCard(
                                movie: tvList[index].toMovie(),
                                isTv: true,
                              ),
                              childCount: tvList.length,
                            ),
                          ),
                        ),
                      if (paginatedTvState.isLoadingMore)
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 24),
                            child: Center(
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.blue,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],

            // ── Empty State if No Media matches Selected Genre ──
            if (activeGenre.id != 'all')
              Builder(
                builder: (context) {
                  final hasTrending = filterMovies(
                    trending.valueOrNull ?? [],
                  ).isNotEmpty;
                  final hasPopular = filterMovies(
                    popular.valueOrNull ?? [],
                  ).isNotEmpty;
                  final hasTopRated = filterMovies(
                    topRated.valueOrNull ?? [],
                  ).isNotEmpty;
                  final hasUpcoming = filterMovies(
                    upcoming.valueOrNull ?? [],
                  ).isNotEmpty;
                  final hasTv = filterTv(
                    popularTv.valueOrNull ?? [],
                  ).isNotEmpty;
                  final hasAnime = filterMovies(
                    animeSection.valueOrNull ?? [],
                  ).isNotEmpty;
                  final hasKDrama = filterMovies(
                    kDramaSection.valueOrNull ?? [],
                  ).isNotEmpty;
                  final hasIndonesia = filterMovies(
                    indonesiaSection.valueOrNull ?? [],
                  ).isNotEmpty;
                  final hasHollywood = filterMovies(
                    hollywoodSection.valueOrNull ?? [],
                  ).isNotEmpty;
                  final hasBollywood = filterMovies(
                    bollywoodSection.valueOrNull ?? [],
                  ).isNotEmpty;

                  final anyLoaded = popular.hasValue || trending.hasValue;
                  final noneMatches =
                      anyLoaded &&
                      !hasTrending &&
                      !hasPopular &&
                      !hasTopRated &&
                      !hasUpcoming &&
                      !hasTv &&
                      !hasAnime &&
                      !hasKDrama &&
                      !hasIndonesia &&
                      !hasHollywood &&
                      !hasBollywood;

                  if (!noneMatches) {
                    return const SliverToBoxAdapter(child: SizedBox.shrink());
                  }

                  return SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 48,
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(
                                  alpha: 0.12,
                                ),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                genreIcon(activeGenre),
                                size: 40,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              s.tr(
                                'Belum Ada Tayangan Genre ${activeGenre.getLocalizedLabel(s.isIndonesian, s.language)}',
                                'No Content in ${activeGenre.getLocalizedLabel(false, s.language)}',
                                '${activeGenre.getLocalizedLabel(false, s.language)} शैली में कोई सामग्री नहीं',
                              ),
                              textAlign: TextAlign.center,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: CinevaTokens.s8),
                            Text(
                              s.tr(
                                'Coba pilih genre lain atau atur ulang ke Semua Genre.',
                                'Try picking another genre or reset to All Genres.',
                                'कोई अन्य शैली चुनने का प्रयास करें या सभी शैलियों पर रीसेट करें।',
                              ),
                              textAlign: TextAlign.center,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: CinevaTokens.s20),
                            ElevatedButton.icon(
                              onPressed: () {
                                ref
                                    .read(selectedHomeGenreProvider.notifier)
                                    .state = GenreConstants
                                    .filters
                                    .first;
                              },
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: Text(
                                s.tr(
                                  'Tampilkan Semua Genre',
                                  'Show All Genres',
                                  'सभी शैलियाँ दिखाएं',
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryActionBg,
                                foregroundColor: AppColors.primaryActionFg,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: CinevaTokens.s20,
                                  vertical: CinevaTokens.s12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    CinevaTokens.radiusControl,
                                  ),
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

            // Edge-to-edge bottom clearance for mobile bottom nav & gesture bar
            SliverToBoxAdapter(
              child: SizedBox(
                height: CinevaEdgeToEdge.shellScrollBottomPadding(
                  context,
                  hasBottomNav: !isWide,
                ),
              ),
            ),
          ],
        ),
          ),
          const StatusBarProtection(),
        ],
      ),
    );
  }
}

/// Netflix-style horizontal row displaying Top 10 titles with rank numbers.
class _Top10HorizontalList extends StatelessWidget {
  final List<Movie> movies;
  const _Top10HorizontalList({required this.movies});

  @override
  Widget build(BuildContext context) {
    final top10 = movies.take(10).toList();

    return RepaintBoundary(
      child: SizedBox(
        height: 255,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: top10.length,
          separatorBuilder: (context, index) => const SizedBox(width: 8),
          itemBuilder: (context, index) {
            return Top10MovieCard(movie: top10[index], rank: index + 1)
                .animate()
                .fadeIn(delay: (40 * index).ms, duration: 350.ms)
                .slideX(begin: 0.1, end: 0, curve: Curves.easeOutCubic);
          },
        ),
      ),
    );
  }
}

/// Horizontal scrollable list of movie cards.
class _MovieHorizontalList extends StatelessWidget {
  final List<Movie> movies;
  const _MovieHorizontalList({required this.movies});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: 255,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: movies.length,
          separatorBuilder: (context, index) => const SizedBox(width: 12),
          itemBuilder: (context, index) {
            return MovieCard(movie: movies[index])
                .animate()
                .fadeIn(delay: (40 * index).ms, duration: 350.ms)
                .slideX(begin: 0.1, end: 0, curve: Curves.easeOutCubic);
          },
        ),
      ),
    );
  }
}

/// Horizontal scrollable list of TV series cards.
class _TvHorizontalList extends StatelessWidget {
  final List<TvSeries> tvShows;
  const _TvHorizontalList({required this.tvShows});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: 255,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: tvShows.length,
          separatorBuilder: (context, index) => const SizedBox(width: 12),
          itemBuilder: (context, index) {
            final tv = tvShows[index];
            final adapted = Movie(
              id: tv.id,
              title: tv.name,
              overview: tv.overview,
              posterPath: tv.posterPath,
              backdropPath: tv.backdropPath,
              voteAverage: tv.voteAverage,
              releaseDate: tv.firstAirDate,
              genreIds: tv.genreIds,
              originalLanguage: tv.originalLanguage,
              originCountry: tv.originCountry,
            );
            return MovieCard(
                  movie: adapted,
                  isTv: true,
                  onTap: () => context.push('/tv/${tv.id}'),
                )
                .animate()
                .fadeIn(delay: (40 * index).ms, duration: 350.ms)
                .slideX(begin: 0.1, end: 0, curve: Curves.easeOutCubic);
          },
        ),
      ),
    );
  }
}

IconData genreIcon(GenreFilter genre) {
  return genre.icon ?? Iconsax.video_circle;
}

/// Generic helper to render a home section with SectionHeader and list only if not empty.
class _SectionWithHeader<T> extends StatelessWidget {
  final String title;
  final IconData icon;
  final AsyncValue<List<T>> asyncData;
  final Widget Function(List<T> filtered) builder;
  final VoidCallback onRetry;
  final VoidCallback onSeeAll;
  final List<T> Function(List<T>) filter;

  const _SectionWithHeader({
    required this.title,
    required this.icon,
    required this.asyncData,
    required this.builder,
    required this.onRetry,
    required this.onSeeAll,
    required this.filter,
  });

  @override
  Widget build(BuildContext context) {
    return asyncData.when(
      data: (items) {
        final filtered = filter(items);
        if (filtered.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SectionHeader(title: title, icon: icon, onSeeAll: onSeeAll),
            const SizedBox(height: 12),
            builder(filtered),
            const SizedBox(height: 32),
          ],
        );
      },
      loading: () => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SectionHeader(title: title, icon: icon, onSeeAll: onSeeAll),
          const SizedBox(height: 12),
          const ShimmerMovieRow(),
          const SizedBox(height: 32),
        ],
      ),
      error: (e, _) =>
          AppErrorWidget(message: 'Gagal memuat $title', onRetry: onRetry),
    );
  }
}

/// Shimmer grid placeholder for the paginated catalog view.
class _MediaShimmerGrid extends StatelessWidget {
  const _MediaShimmerGrid();

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final crossAxisCount = adaptivePosterGridColumns(screenWidth);
    final childAspectRatio = adaptivePosterGridAspectRatio(screenWidth);

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        childAspectRatio: childAspectRatio,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: 12,
      itemBuilder: (_, _) =>
          const ShimmerLoading(width: 135, height: 245, borderRadius: 14),
    );
  }
}
