import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/platform/cineva_scroll_behavior.dart';
import '../core/platform/edge_to_edge.dart';
import '../features/backup/data/auto_backup_service.dart';
import '../features/player/presentation/widgets/mini_player_overlay.dart';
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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AutoBackupService.checkAndRunScheduledBackup(ref);
    });
  }

  @override
  void dispose() {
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
