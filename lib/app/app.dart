import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/platform/cineva_scroll_behavior.dart';
import '../core/platform/edge_to_edge.dart';
import '../features/backup/data/auto_backup_service.dart';
import '../features/player/presentation/widgets/mini_player_overlay.dart';
import '../features/rating/data/services/rating_prompt_service.dart';
import '../features/rating/domain/models/rating_prompt_config.dart';
import '../features/rating/presentation/widgets/app_rating_modal.dart';
import '../features/updater/presentation/providers/app_update_provider.dart';
import '../features/updater/presentation/screens/mandatory_update_screen.dart';
import '../features/youtube/data/services/youtube_media_notification_service.dart';
import '../features/youtube/presentation/providers/youtube_providers.dart';
import 'routes/app_router.dart';
import 'theme/app_colors.dart';
import 'theme/app_theme.dart';

/// Root widget for Cineva application.
class CinevaApp extends ConsumerStatefulWidget {
  const CinevaApp({super.key});

  @override
  ConsumerState<CinevaApp> createState() => _CinevaAppState();
}

class _CinevaAppState extends ConsumerState<CinevaApp>
    with WidgetsBindingObserver {
  StreamSubscription<RatingPromptConfig?>? _ratingPromptSub;
  RatingPromptConfig? _pendingRatingPrompt;
  bool _isRatingSheetOpen = false;
  String? _lastPresentedPromptId;

  bool _isNonBottomSheetRoute(String path) {
    return path.startsWith('/splash') ||
        path.startsWith('/onboarding') ||
        path.startsWith('/player') ||
        path.startsWith('/story') ||
        path.startsWith('/youtube/watch') ||
        path.startsWith('/live-tv/player');
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    appRouter.routerDelegate.addListener(_onRouteChangedForRatingPrompt);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AutoBackupService.checkAndRunScheduledBackup(ref);
      _startGlobalRatingPromptListener();
    });
  }

  void _onRouteChangedForRatingPrompt() {
    if (_pendingRatingPrompt == null) return;
    Future.delayed(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      _tryPresentRatingBottomSheet();
    });
  }

  void _startGlobalRatingPromptListener() {
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) return;
    _ratingPromptSub?.cancel();
    _ratingPromptSub = RatingPromptService.watchActivePrompt().listen(
      (prompt) {
        if (!mounted) return;
        _pendingRatingPrompt = prompt;
        if (prompt != null) {
          _tryPresentRatingBottomSheet();
        }
      },
      onError: (_) {},
    );
  }

  Future<void> _tryPresentRatingBottomSheet() async {
    final prompt = _pendingRatingPrompt;
    if (!mounted || prompt == null) return;
    if (_isRatingSheetOpen ||
        _lastPresentedPromptId == prompt.promptId ||
        RatingPromptService.wasPromptShownInSession(prompt.promptId)) {
      return;
    }

    // Re-check local completion/snooze in case user already answered inside PlayerScreen
    final stillEligible = RatingPromptService.shouldShowPrompt(
      config: prompt,
      completedIds: RatingPromptService.getCompletedPromptIds(),
      snoozedUntil: RatingPromptService.getSnoozedUntil(prompt.promptId),
    );
    if (!stillEligible) {
      _pendingRatingPrompt = null;
      return;
    }

    // Never open bottom sheet while PlayerScreen is mounted (PlayerScreen handles it via side panel)
    if (RatingPromptService.isPlayerScreenActive) return;

    final config = appRouter.routerDelegate.currentConfiguration;
    final topLocation = config.isNotEmpty
        ? config.last.matchedLocation
        : appRouter.routeInformationProvider.value.uri.path;
    final fullUriPath = config.uri.path;

    // PlayerScreen displays Rating seamlessly as a video-shrinking right side panel;
    // splash/onboarding/story shouldn't be interrupted by a bottom sheet.
    if (_isNonBottomSheetRoute(topLocation) ||
        _isNonBottomSheetRoute(fullUriPath)) {
      return;
    }

    final navCtx = appRouter.routerDelegate.navigatorKey.currentContext;
    if (navCtx == null || !navCtx.mounted) return;

    _isRatingSheetOpen = true;
    _lastPresentedPromptId = prompt.promptId;
    RatingPromptService.markPromptShownInSession(prompt.promptId);
    _pendingRatingPrompt = null;
    try {
      await AppRatingModal.show(navCtx, config: prompt);
    } finally {
      _isRatingSheetOpen = false;
    }
  }

  @override
  void dispose() {
    appRouter.routerDelegate.removeListener(_onRouteChangedForRatingPrompt);
    _ratingPromptSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      AutoBackupService.checkAndRunScheduledBackup(ref);
      // Dismiss background-only YouTube media notification once user returns to Cineva
      if (ref.read(youtubePipProvider) != null) {
        YouTubeMediaNotificationService.instance.dismiss();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      final pip = ref.read(youtubePipProvider);
      if (pip != null && pip.isPlaying) {
        _bindPipMediaNotificationActions();
        YouTubeMediaNotificationService.instance.showOrUpdate(
          title: pip.detail.video.title,
          channelName: pip.detail.video.displayChannelName,
          thumbnailUrl: pip.detail.video.highResThumbnailUrl,
          isPlaying: pip.isPlaying,
          position: pip.position,
          duration: pip.duration,
        );
      }
    }
  }

  void _bindPipMediaNotificationActions() {
    YouTubeMediaNotificationService.instance.setActionHandler((action) {
      final notifier = ref.read(youtubePipProvider.notifier);
      final pip = ref.read(youtubePipProvider);
      if (pip == null) return;
      switch (action) {
        case YouTubeMediaNotificationAction.play:
          notifier.setPlaying(true);
          break;
        case YouTubeMediaNotificationAction.pause:
          notifier.setPlaying(false);
          break;
        case YouTubeMediaNotificationAction.togglePlayPause:
          notifier.togglePlayPause();
          break;
        case YouTubeMediaNotificationAction.rewind10:
          notifier.seekBy(const Duration(seconds: -10));
          break;
        case YouTubeMediaNotificationAction.forward10:
          notifier.seekBy(const Duration(seconds: 10));
          break;
        case YouTubeMediaNotificationAction.stop:
          notifier.closePip();
          return;
      }
      final updated = ref.read(youtubePipProvider);
      if (updated != null) {
        YouTubeMediaNotificationService.instance.showOrUpdate(
          title: updated.detail.video.title,
          channelName: updated.detail.video.displayChannelName,
          thumbnailUrl: updated.detail.video.highResThumbnailUrl,
          isPlaying: updated.isPlaying,
          position: updated.position,
          duration: updated.duration,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isMandatoryUpdate = ref.watch(
      appUpdateProvider.select(
        (state) => state.updateInfo?.isMandatoryUpdate == true,
      ),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: CinevaEdgeToEdge.overlayStyle,
      child: MaterialApp.router(
        title: 'Cineva',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        routerConfig: appRouter,
        scrollBehavior: const CinevaScrollBehavior(),
        builder: (context, child) {
          return Container(
            color: AppColors.background,
            child: Stack(
              fit: StackFit.expand,
              children: [
                child ?? const SizedBox.shrink(),
                const MiniPlayerOverlay(),
                if (isMandatoryUpdate)
                  const Positioned.fill(
                    child: MandatoryUpdateScreen(),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
