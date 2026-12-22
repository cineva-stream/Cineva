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
class MainShell extends ConsumerStatefulWidget {
  final Widget child;
  const MainShell({super.key, required this.child});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  static const double _hideScrollThresholdPx = 18.0;
  static const double _showScrollThresholdPx = 12.0;

  bool _isHomeBottomNavVisible = true;
  double _homeScrollDeltaAccumulator = 0.0;
  String _lastRouteLocation = '';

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

  bool _handleHomeScrollNotification(ScrollNotification notification) {
    // Only respond to Home's primary vertical scrollable (ignore horizontal carousels & nested lists).
    if (notification.metrics.axis != Axis.vertical || notification.depth != 0) {
      return false;
    }

    final metrics = notification.metrics;

    // Always reveal the bottom nav when the user returns to the very top of Home.
    if (metrics.pixels <= 0.0) {
      _homeScrollDeltaAccumulator = 0.0;
      if (!_isHomeBottomNavVisible) {
        setState(() => _isHomeBottomNavVisible = true);
      }
      return false;
    }

    // Ignore rubber-band overscroll bounce at the bottom edge so it never falsely flickers.
    if (metrics.maxScrollExtent > 0 &&
        metrics.pixels >= metrics.maxScrollExtent) {
      return false;
    }

    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta ?? 0.0;
      if (delta == 0.0) return false;

      if (delta > 0) {
        // Finger swiping bottom -> top (scrolling down feed) => smooth slide down & hide
        _homeScrollDeltaAccumulator = _homeScrollDeltaAccumulator < 0
            ? delta
            : _homeScrollDeltaAccumulator + delta;
        if (_isHomeBottomNavVisible &&
            _homeScrollDeltaAccumulator >= _hideScrollThresholdPx &&
            metrics.pixels > 24.0) {
          _homeScrollDeltaAccumulator = 0.0;
          setState(() => _isHomeBottomNavVisible = false);
        }
      } else {
        // Finger swiping top -> bottom (scrolling up feed) => smooth slide up & show
        _homeScrollDeltaAccumulator = _homeScrollDeltaAccumulator > 0
            ? delta
            : _homeScrollDeltaAccumulator + delta;
        if (!_isHomeBottomNavVisible &&
            _homeScrollDeltaAccumulator <= -_showScrollThresholdPx) {
          _homeScrollDeltaAccumulator = 0.0;
          setState(() => _isHomeBottomNavVisible = true);
        }
      }
    }

    return false;
  }

  void _onTapBottomNav(BuildContext context, int index) {
    if (!_isHomeBottomNavVisible) {
      setState(() {
        _isHomeBottomNavVisible = true;
        _homeScrollDeltaAccumulator = 0.0;
      });
    }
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

  void _onTapRail(BuildContext context, int index) {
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
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final currentIndex = _currentIndex(context);
    final location = GoRouterState.of(context).uri.toString();
    final isHome = currentIndex == 0;
    final isWatchlist = location.startsWith('/watchlist');
    final isLiveTv = location.startsWith('/live-tv');

    // Reset Home scroll-hide state cleanly whenever navigating between routes
    if (_lastRouteLocation != location) {
      _lastRouteLocation = location;
      if (!isHome) {
        _isHomeBottomNavVisible = true;
        _homeScrollDeltaAccumulator = 0.0;
      }
    }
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
    final bool isBottomNavHiddenByScroll =
        showMobileBottomNav && isHome && !_isHomeBottomNavVisible;

    const double bottomNavTopPad = 4.0;
    const double bottomNavTopBorder = 0.0;
    final double bottomNavBottomPad = bottomPadding > 0 ? bottomPadding : 4.0;
    final double bottomNavBarInnerHeight = isCompact ? 54.0 : 56.0;
    final double mobileBottomNavTotalHeight =
        bottomNavBarInnerHeight +
        bottomNavTopPad +
        bottomNavBottomPad +
        bottomNavTopBorder;

    Widget mobileBody;
    if (showMobileBottomNav && isHome) {
      // On Home: extendBody is true so the bottom nav smoothly glides off-screen
      // over the feed with zero viewport reflow or scroll jump.
      mobileBody = NotificationListener<ScrollNotification>(
        onNotification: _handleHomeScrollNotification,
        child: widget.child,
      );
    } else if (showMobileBottomNav) {
      mobileBody = Builder(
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
            return widget.child;
          }
          return MediaQuery(
            data: bodyMq.copyWith(
              viewInsets: bodyMq.viewInsets.copyWith(
                bottom: adjustedBottomInset,
              ),
            ),
            child: widget.child,
          );
        },
      );
    } else {
      mobileBody = widget.child;
    }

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
        backgroundColor: (showMobileBottomNav && !isHome)
            ? AppColors.chromeRail
            : AppColors.background,
        // Extend behind bottom bar on Home (for butter-smooth GPU slide-down/up
        // with zero scroll reflow) or when the nav bar is hidden; keep non-Home
        // tabs strictly above the docked bar so Search/LiveTV IME layout stays exact.
        extendBody: !isWideScreen && (shouldHideBottomNav || isHome),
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
                            onDestinationSelected: (idx) => _onTapRail(context, idx),
                            isTv: isTv,
                          ),
                        Expanded(
                          child: FocusTraversalGroup(
                            child: widget.child,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            : mobileBody,
        bottomNavigationBar: !showMobileBottomNav
            ? null
            : ClipRect(
                child: AnimatedSlide(
                  key: const Key('main_shell_bottom_nav_slide'),
                  offset: isBottomNavHiddenByScroll
                      ? const Offset(0, 1)
                      : Offset.zero,
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeInOutCubic,
                  child: IgnorePointer(
                    key: const Key('main_shell_bottom_nav_ignore_pointer'),
                    ignoring: isBottomNavHiddenByScroll,
                    child: ColoredBox(
                      color: AppColors.chromeRail,
                      child: Container(
                        padding: EdgeInsets.only(
                          top: bottomNavTopPad,
                          bottom: bottomNavBottomPad,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.chromeRail,
                          border: AppColors.isLight
                              ? Border(
                                  top: BorderSide(
                                    color: AppColors.hairline,
                                    width: 1.0,
                                  ),
                                )
                              : null,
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
                                onTap: () => _onTapBottomNav(context, 0),
                              ),
                              _NavTab(
                                icon: Icons.live_tv_outlined,
                                activeIcon: Icons.live_tv_rounded,
                                label: s.navLiveTv,
                                isActive: currentIndex == 1,
                                isCompact: isCompact,
                                onTap: () => _onTapBottomNav(context, 1),
                              ),
                              _NavTab(
                                icon: Icons.search_rounded,
                                activeIcon: Icons.search_rounded,
                                label: s.navSearch,
                                isActive: currentIndex == 2,
                                isCompact: isCompact,
                                onTap: () => _onTapBottomNav(context, 2),
                              ),
                              _NavTab(
                                icon: Icons.history_rounded,
                                activeIcon: Icons.history_rounded,
                                label: s.navHistory,
                                isActive: currentIndex == 3,
                                isCompact: isCompact,
                                onTap: () => _onTapBottomNav(context, 3),
                              ),
                              _NavTab(
                                icon: Icons.settings_outlined,
                                activeIcon: Icons.settings_rounded,
                                label: s.navSettings,
                                isActive: currentIndex == 4,
                                isCompact: isCompact,
                                onTap: () => _onTapBottomNav(context, 4),
                              ),
                            ],
                          ),
                        ),
                      ),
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
