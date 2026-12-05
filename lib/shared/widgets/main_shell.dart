import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/cineva_tokens.dart';
import '../../core/localization/app_language_provider.dart';
import '../../core/platform/device_form_factor.dart';
import '../../features/live_tv/presentation/providers/live_tv_providers.dart';
import '../../features/search/presentation/screens/search_screen.dart';
import 'adaptive_nav_rail.dart';
import 'desktop_window_caption.dart';
import 'exit_confirmation_bottom_sheet.dart';

/// Lightweight, modern, and adaptive navigation shell.
///
/// Automatically adapts to device form factor:
/// - Smartphone: BottomNavigationBar with edge-to-edge system padding.
/// - Android TV & Windows Desktop: Modern Left Navigation Rail with D-Pad focus & hover states.
class MainShell extends ConsumerWidget {
  final Widget child;
  const MainShell({super.key, required this.child});

  int _currentIndex(BuildContext context) {
    final location = GoRouterState.of(context).uri.toString();
    if (location.startsWith('/live-tv')) return 1;
    if (location.startsWith('/search') || location.startsWith('/platform')) return 2;
    if (location.startsWith('/history')) return 3;
    if (location.startsWith('/settings')) return 4;
    if (location == '/' || location.startsWith('/?')) return 0;
    return -1;
  }

  int _currentRailIndex(BuildContext context) {
    final location = GoRouterState.of(context).uri.toString();
    if (location.startsWith('/live-tv')) return 1;
    if (location.startsWith('/search') || location.startsWith('/platform')) return 2;
    if (location.startsWith('/watchlist')) return 3;
    if (location.startsWith('/history')) return 4;
    if (location.startsWith('/settings')) return 5;
    if (location == '/' || location.startsWith('/?')) return 0;
    return 0;
  }

  void _onTapBottomNav(BuildContext context, WidgetRef ref, int index) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    switch (index) {
      case 0:
        resetSearchState(ref);
        context.go('/');
        break;
      case 1:
        context.go('/live-tv');
        break;
      case 2:
        if (_currentIndex(context) == 2 &&
            ref.read(searchQueryProvider).isNotEmpty) {
          resetSearchState(ref);
        }
        context.go('/search');
        break;
      case 3:
        context.go('/history');
        break;
      case 4:
        context.go('/settings');
        break;
    }
  }

  void _onTapRail(BuildContext context, WidgetRef ref, int index) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    switch (index) {
      case 0:
        resetSearchState(ref);
        context.go('/');
        break;
      case 1:
        context.go('/live-tv');
        break;
      case 2:
        if (_currentRailIndex(context) == 2 &&
            ref.read(searchQueryProvider).isNotEmpty) {
          resetSearchState(ref);
        }
        context.go('/search');
        break;
      case 3:
        context.go('/watchlist');
        break;
      case 4:
        context.go('/history');
        break;
      case 5:
        context.go('/settings');
        break;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appStringsProvider);
    final currentIndex = _currentIndex(context);
    final location = GoRouterState.of(context).uri.toString();
    final isWatchlist = location.startsWith('/watchlist');
    final isLiveTv = location.startsWith('/live-tv');
    final isLiveTvPlaying = ref.watch(liveTvIsPlayingProvider);
    final isLiveTvFullscreen = ref.watch(liveTvFullscreenProvider);
    final mediaQuery = MediaQuery.of(context);
    final dpr = mediaQuery.devicePixelRatio > 0 ? mediaQuery.devicePixelRatio : 1.0;
    final rawBottomInset = mediaQuery.viewPadding.bottom > 0
        ? mediaQuery.viewPadding.bottom
        : mediaQuery.padding.bottom;
    // Snap bottom inset upward to physical pixel boundary so zero 1px subpixel
    // gap can ever appear beneath the docked bottom navigation bar on Skia.
    final bottomPadding = (rawBottomInset * dpr).ceil() / dpr;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isCompact = screenWidth < 360;

    final isTv = ref.watch(isTvProvider);
    final isWideScreen = isWideScreenLayout(context, isTv: isTv);

    // Smoothly hide bottom nav bar when on Watchlist or when Live TV is actively streaming
    final bool shouldHideBottomNav =
        isWatchlist || (isLiveTv && (isLiveTvPlaying || isLiveTvFullscreen));
    final bool showMobileBottomNav = !isWideScreen && !shouldHideBottomNav;

    const double bottomNavTopPad = 4.0;
    const double bottomNavTopBorder = 1.0;
    final double bottomNavBottomPad = bottomPadding > 0 ? bottomPadding : 4.0;
    final double bottomNavBarInnerHeight = isCompact ? 54.0 : 56.0;
    final double mobileBottomNavTotalHeight =
        bottomNavBarInnerHeight +
        bottomNavTopPad +
        bottomNavBottomPad +
        bottomNavTopBorder;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (isLiveTv && (isLiveTvFullscreen || isLiveTvPlaying)) {
          ref.read(liveTvFullscreenProvider.notifier).state = false;
          ref.read(liveTvIsPlayingProvider.notifier).state = false;
          context.go('/');
          return;
        }
        if (location.startsWith('/platform')) {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/search');
          }
          return;
        }
        if (isWatchlist) {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/');
          }
          return;
        }
        final currentIdx = _currentIndex(context);
        if (currentIdx != 0) {
          // If anywhere other than Beranda, back button returns to Beranda and resets search
          resetSearchState(ref);
          context.go('/');
        } else {
          // If already on Beranda, show smooth exit confirmation bottom sheet
          await ExitConfirmationBottomSheet.show(context);
        }
      },
      child: Scaffold(
        backgroundColor: showMobileBottomNav
            ? AppColors.chromeRail
            : AppColors.background,
        // Keep body strictly above the opaque docked bottom navigation bar so
        // scrolling content can never bleed underneath as a bottom hairline.
        // Only extend behind system bottom bar when the nav bar is hidden.
        extendBody: !isWideScreen && shouldHideBottomNav,
        extendBodyBehindAppBar: !isWideScreen,
        resizeToAvoidBottomInset: false,
        body: isWideScreen
            ? Column(
                children: [
                  const DesktopWindowCaption(title: 'Cineva'),
                  Expanded(
                    child: Row(
                      children: [
                        if (!(isLiveTv && isLiveTvFullscreen))
                          AdaptiveNavRail(
                            currentIndex: _currentRailIndex(context),
                            onDestinationSelected: (idx) => _onTapRail(context, ref, idx),
                            isTv: isTv,
                          ),
                        Expanded(
                          child: FocusTraversalGroup(
                            child: child,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            : (showMobileBottomNav
                  ? Builder(
                      builder: (bodyContext) {
                        // MainShell's Scaffold has `resizeToAvoidBottomInset: false`
                        // and `extendBody: false`, so its body already stops above
                        // the docked bottomNavigationBar. Subtract the bottom nav
                        // height from `viewInsets.bottom` so nested Scaffolds
                        // (e.g. SearchScreen, LiveTvScreen) never double-subtract
                        // the bottom bar height and leave a black gap above the IME.
                        final bodyMq = MediaQuery.of(bodyContext);
                        final adjustedBottomInset = math.max(
                          0.0,
                          bodyMq.viewInsets.bottom - mobileBottomNavTotalHeight,
                        );
                        if (adjustedBottomInset == bodyMq.viewInsets.bottom) {
                          return child;
                        }
                        return MediaQuery(
                          data: bodyMq.copyWith(
                            viewInsets: bodyMq.viewInsets.copyWith(
                              bottom: adjustedBottomInset,
                            ),
                          ),
                          child: child,
                        );
                      },
                    )
                  : child),
        bottomNavigationBar: !showMobileBottomNav
            ? null
            : ColoredBox(
                color: AppColors.chromeRail,
                child: Container(
                  padding: EdgeInsets.only(
                    top: bottomNavTopPad,
                    bottom: bottomNavBottomPad,
                  ),
                  decoration: const BoxDecoration(
                    color: AppColors.chromeRail,
                    border: Border(
                      top: BorderSide(
                        color: AppColors.hairline,
                        width: bottomNavTopBorder,
                      ),
                    ),
                  ),
                  child: SizedBox(
                    height: bottomNavBarInnerHeight,
                    child: Row(
                      children: [
                        _NavTab(
                          icon: Icons.home_outlined,
                          activeIcon: Icons.home_rounded,
                          label: s.navHome,
                          isActive: currentIndex == 0,
                          isCompact: isCompact,
                          onTap: () => _onTapBottomNav(context, ref, 0),
                        ),
                        _NavTab(
                          icon: Icons.live_tv_outlined,
                          activeIcon: Icons.live_tv_rounded,
                          label: s.navLiveTv,
                          isActive: currentIndex == 1,
                          isCompact: isCompact,
                          onTap: () => _onTapBottomNav(context, ref, 1),
                        ),
                        _NavTab(
                          icon: Icons.search_rounded,
                          activeIcon: Icons.search_rounded,
                          label: s.navSearch,
                          isActive: currentIndex == 2,
                          isCompact: isCompact,
                          onTap: () => _onTapBottomNav(context, ref, 2),
                        ),
                        _NavTab(
                          icon: Icons.history_rounded,
                          activeIcon: Icons.history_rounded,
                          label: s.navHistory,
                          isActive: currentIndex == 3,
                          isCompact: isCompact,
                          onTap: () => _onTapBottomNav(context, ref, 3),
                        ),
                        _NavTab(
                          icon: Icons.settings_outlined,
                          activeIcon: Icons.settings_rounded,
                          label: s.navSettings,
                          isActive: currentIndex == 4,
                          isCompact: isCompact,
                          onTap: () => _onTapBottomNav(context, ref, 4),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// Static, minimalist navigation tab with zero animation overhead and adaptive scaling for 720p screens.
class _NavTab extends StatelessWidget {
  final IconData icon;
  final IconData? activeIcon;
  final String label;
  final bool isActive;
  final bool isCompact;
  final VoidCallback onTap;

  const _NavTab({
    required this.icon,
    this.activeIcon,
    required this.label,
    required this.isActive,
    this.isCompact = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final activeTextColor = AppColors.textPrimary;
    final inactiveColor = AppColors.textMuted;
    final displayIcon = (isActive && activeIcon != null) ? activeIcon! : icon;

    return Expanded(
      child: InkResponse(
        onTap: onTap,
        highlightShape: BoxShape.rectangle,
        splashColor: AppColors.textPrimary.withValues(alpha: 0.06),
        radius: 28,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: CinevaTokens.durationFast,
              curve: CinevaTokens.curve,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: isActive
                    ? AppColors.surfaceElevated
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(CinevaTokens.radiusControl),
                border: isActive
                    ? Border.all(color: AppColors.hairline, width: 1.0)
                    : null,
              ),
              child: Icon(
                displayIcon,
                size: 20,
                color: isActive ? AppColors.primary : inactiveColor,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: isCompact ? 11 : 11.5,
                fontWeight: isActive ? FontWeight.w500 : FontWeight.w400,
                color: isActive ? activeTextColor : inactiveColor,
                letterSpacing: 0,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
