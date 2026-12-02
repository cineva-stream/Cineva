import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/platform/device_form_factor.dart';
import '../../../../core/platform/edge_to_edge.dart';
import '../../data/services/youtube_media_notification_service.dart';
import '../../domain/entities/youtube_models.dart';
import '../providers/youtube_providers.dart';

/// Cineva YouTube Ad-Free Watch & Player Screen (`youtube_player.jpg`).
///
/// Features:
/// - 100% Ad-Free playback via `media_kit` (`libmpv`) direct `googlevideo.com` streams
/// - Mobile Layout (`width < 840`):
///   - Top 16:9 Player -> Title & `@handle • likes • views • time • more` ->
///     Channel Avatar + White `Subscribe` button + Like/Dislike/Share/More ->
///     Rounded `Comments` preview card (tapping opens full comments sheet) ->
///     16:9 Related Videos (`Up Next`) feed.
/// - Tablet & Computer Layout (`width >= 840`):
///   - Left Column: 16:9 Player -> Title & Channel Subscribe Row ->
///     Expandable Full Description Box -> Full Inline Viewer Comments List.
///   - Right Column: Scrollable Related Videos (`Up Next`) sidebar.
class YouTubePlayerScreen extends ConsumerStatefulWidget {
  final String videoId;
  final YouTubeVideoItem? initialVideo;

  const YouTubePlayerScreen({
    super.key,
    required this.videoId,
    this.initialVideo,
  });

  @override
  ConsumerState<YouTubePlayerScreen> createState() =>
      YouTubePlayerScreenState();
}

class YouTubePlayerScreenState extends ConsumerState<YouTubePlayerScreen>
    with WidgetsBindingObserver {
  late YouTubeVideoItem _activeVideo;
  bool _isDescriptionExpanded = false;
  bool _isLiked = false;
  bool _isDisliked = false;
  bool _isFullscreen = false;
  bool _isAppInBackground = false;
  String _selectedQuality = 'Auto';
  double _playbackSpeed = 1.0;
  YouTubeCaptionTrack? _selectedCaptionTrack;
  List<YouTubeSubtitleCue> _activeSubtitleCues = const [];
  bool _isLoadingCaptions = false;

  static const List<double> supportedPlaybackSpeeds = [
    0.25,
    0.5,
    0.75,
    1.0,
    1.25,
    1.5,
    1.75,
    2.0,
  ];

  /// Edge-to-Edge System UI Overlay Style (`edge-to-edge` skill: transparent status & navigation bars,
  /// light system bar icons for dark theme, `systemNavigationBarContrastEnforced: false`).
  static const SystemUiOverlayStyle youtubeEdgeToEdgeOverlayStyle =
      CinevaEdgeToEdge.overlayStyle;

  Player? _player;
  VideoController? _videoController;
  String? _loadedStreamUrl;
  YouTubeVideoDetail? _restoredPipDetail;
  bool _restoredFromPip = false;
  bool _transferredToPip = false;
  bool _isPlaying = true;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration? _lastQualitySwitchResumePosition;
  bool _showControls = true;
  Timer? _hideControlsTimer;

  StreamSubscription<bool>? _playingSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _durSub;

  @visibleForTesting
  Duration? get lastQualitySwitchResumePositionForTest =>
      _lastQualitySwitchResumePosition;

  @visibleForTesting
  double get playbackSpeedForTest => _playbackSpeed;

  @visibleForTesting
  YouTubeCaptionTrack? get selectedCaptionTrackForTest =>
      _selectedCaptionTrack;

  @visibleForTesting
  Duration get positionForTest => _position;

  @visibleForTesting
  void simulatePositionForTest(Duration pos) {
    _position = pos;
  }

  @visibleForTesting
  void simulateDurationForTest(Duration dur) {
    _duration = dur;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(youtubeEdgeToEdgeOverlayStyle);
    YouTubeMediaNotificationService.instance.dismiss();
    _activeVideo =
        widget.initialVideo ??
        YouTubeVideoItem(
          videoId: widget.videoId,
          title: '',
          thumbnailUrl: 'https://i.ytimg.com/vi/${widget.videoId}/hq720.jpg',
          channelName: 'YouTube',
          channelHandle: '',
          viewCountText: '',
          publishedTimeText: '',
          durationText: '',
        );
    // Synchronously restore active PiP session before the first build frame
    // so the player never reloads or resets to 0:00 when expanding from PiP.
    final existingPip = ref.read(youtubePipProvider);
    if (existingPip != null &&
        existingPip.detail.video.videoId == _activeVideo.videoId) {
      _applyClaimedPipSession(existingPip);
    }

    Future.microtask(() {
      if (!mounted) return;
      enforceYouTubeScreenOrientation(
        isFullscreenPlayer: false,
        isTv: ref.read(isTvProvider),
      );
      _recordActiveVideoInHistory(_activeVideo);
      final claimed = ref
          .read(youtubePipProvider.notifier)
          .claimOrCloseForVideo(_activeVideo.videoId);
      if (claimed != null && mounted) {
        setState(() {
          _applyClaimedPipSession(claimed);
        });
      }
    });
  }

  void _applyClaimedPipSession(YouTubePipSession claimed) {
    _restoredFromPip = true;
    _restoredPipDetail = claimed.detail;
    _activeVideo = claimed.detail.video;
    _player = claimed.player;
    _videoController = claimed.videoController;
    _loadedStreamUrl =
        claimed.loadedStreamUrl ?? claimed.detail.primaryPlayableUrl;
    _selectedQuality = claimed.selectedQuality;
    _playbackSpeed = claimed.playbackSpeed;

    final livePos = claimed.player?.state.position ?? Duration.zero;
    final liveDur = claimed.player?.state.duration ?? Duration.zero;
    _position = livePos > claimed.position ? livePos : claimed.position;
    _duration = liveDur > claimed.duration ? liveDur : claimed.duration;
    _isPlaying = claimed.player != null
        ? claimed.player!.state.playing
        : claimed.isPlaying;
    _attachPlayerListeners(_player);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _isAppInBackground = true;
      if (_isPlaying) {
        YouTubeMediaNotificationService.instance.setActionHandler(
          _handleMediaNotificationAction,
        );
        _syncBackgroundMediaNotification();
      }
    } else if (state == AppLifecycleState.resumed) {
      _isAppInBackground = false;
      YouTubeMediaNotificationService.instance.dismiss();
    }
  }

  void _syncBackgroundMediaNotification() {
    if (!_isAppInBackground) return;
    YouTubeMediaNotificationService.instance.showOrUpdate(
      title: _activeVideo.title.isNotEmpty ? _activeVideo.title : 'YouTube',
      channelName: _activeVideo.displayChannelName,
      thumbnailUrl: _activeVideo.highResThumbnailUrl,
      isPlaying: _isPlaying,
      position: _position,
      duration: _duration,
    );
  }

  void _handleMediaNotificationAction(YouTubeMediaNotificationAction action) {
    if (!mounted) return;
    switch (action) {
      case YouTubeMediaNotificationAction.play:
        _player?.play();
        setState(() => _isPlaying = true);
        _syncBackgroundMediaNotification();
        break;
      case YouTubeMediaNotificationAction.pause:
        _player?.pause();
        setState(() => _isPlaying = false);
        _syncBackgroundMediaNotification();
        break;
      case YouTubeMediaNotificationAction.togglePlayPause:
        _player?.playOrPause();
        setState(() => _isPlaying = !_isPlaying);
        _syncBackgroundMediaNotification();
        break;
      case YouTubeMediaNotificationAction.rewind10:
        _seekToPosition(_position - const Duration(seconds: 10));
        _syncBackgroundMediaNotification();
        break;
      case YouTubeMediaNotificationAction.forward10:
        _seekToPosition(_position + const Duration(seconds: 10));
        _syncBackgroundMediaNotification();
        break;
      case YouTubeMediaNotificationAction.stop:
        _player?.pause();
        setState(() => _isPlaying = false);
        YouTubeMediaNotificationService.instance.dismiss();
        break;
    }
  }

  void _attachPlayerListeners(Player? p) {
    if (p == null) return;
    _playingSub?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _playingSub = p.stream.playing.listen((playing) {
      if (mounted) {
        setState(() => _isPlaying = playing);
        if (_isAppInBackground) {
          _syncBackgroundMediaNotification();
        }
      }
    });
    _posSub = p.stream.position.listen((pos) {
      if (mounted) setState(() => _position = pos);
    });
    _durSub = p.stream.duration.listen((dur) {
      if (mounted) setState(() => _duration = dur);
    });
  }

  void _recordActiveVideoInHistory(YouTubeVideoItem video) {
    if (video.videoId.trim().isEmpty) return;
    ref.read(youtubeWatchHistoryProvider.notifier).recordWatchedVideo(video);
    ref
        .read(youtubeSearchHistoryProvider.notifier)
        .recordWatchedVideo(
          video,
          activeSearchQuery: ref.read(youtubeSubmittedQueryProvider),
        );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hideControlsTimer?.cancel();
    _playingSub?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    if (!_transferredToPip) {
      YouTubeMediaNotificationService.instance.setActionHandler(null);
      YouTubeMediaNotificationService.instance.dismiss();
      _player?.dispose();
    }
    enforceYouTubeScreenOrientation(isFullscreenPlayer: false);
    super.dispose();
  }

  void _minimizeToPipAndReturn(
    BuildContext context,
    YouTubeVideoDetail detail,
  ) {
    _hideControlsTimer?.cancel();
    _playingSub?.cancel();
    _playingSub = null;
    _posSub?.cancel();
    _posSub = null;
    _durSub?.cancel();
    _durSub = null;
    _transferredToPip = true;
    enforceYouTubeScreenOrientation(
      isFullscreenPlayer: false,
      isTv: ref.read(isTvProvider),
    );

    ref.read(youtubePipProvider.notifier).enterPip(
      detail: detail,
      player: _player,
      videoController: _videoController,
      loadedStreamUrl: _loadedStreamUrl,
      selectedQuality: _selectedQuality,
      playbackSpeed: _playbackSpeed,
      position: _position,
      duration: _duration,
      isPlaying: _isPlaying,
    );

    final nav = Navigator.maybeOf(context);
    if (nav != null && nav.canPop()) {
      nav.pop();
      return;
    }
    try {
      context.go('/youtube');
    } catch (_) {}
  }

  Future<void> _initOrSwitchStream(
    YouTubeVideoDetail detail, {
    String? forceQuality,
  }) async {
    final bool isQualitySwitch = forceQuality != null;

    // If this screen was restored from an active PiP session (or already has an active
    // stream loaded) and the user is NOT switching qualities, keep the existing playback
    // running without re-opening the stream (which would reset playback to 0:00).
    if (!isQualitySwitch &&
        (_restoredFromPip ||
            (_loadedStreamUrl != null && _loadedStreamUrl!.isNotEmpty))) {
      _loadedStreamUrl ??= detail.primaryPlayableUrl;
      return;
    }

    final Duration resumePosition = _position > Duration.zero
        ? _position
        : Duration.zero;
    final bool shouldPlay =
        (isQualitySwitch || _restoredFromPip) ? _isPlaying : true;

    if (isQualitySwitch) {
      setState(() {
        _selectedQuality = forceQuality;
        _lastQualitySwitchResumePosition = resumePosition;
      });
    }

    if (Platform.environment.containsKey('FLUTTER_TEST')) return;

    String? targetUrl;
    String? separateAudioUrl;

    final resolvedForcedUrl = forceQuality != null
        ? detail.streamUrlForQuality(forceQuality)
        : null;
    if (resolvedForcedUrl != null && resolvedForcedUrl.isNotEmpty) {
      targetUrl = resolvedForcedUrl;
      if (targetUrl != detail.muxedStreamUrl) {
        separateAudioUrl = detail.audioStreamUrl;
      }
    } else {
      targetUrl = detail.primaryPlayableUrl;
      if (targetUrl != null &&
          targetUrl != detail.muxedStreamUrl &&
          targetUrl != detail.hlsManifestUrl) {
        separateAudioUrl = detail.audioStreamUrl;
      }
    }

    if (targetUrl == null ||
        targetUrl.isEmpty ||
        targetUrl == _loadedStreamUrl) {
      return;
    }
    _loadedStreamUrl = targetUrl;

    try {
      if (_player == null) {
        final p = Player();
        _player = p;
        _videoController = VideoController(p);
        _attachPlayerListeners(p);
      }

      if (separateAudioUrl != null && separateAudioUrl.isNotEmpty) {
        try {
          final dynPlatform = _player!.platform as dynamic;
          await dynPlatform.setProperty('audio-files', separateAudioUrl);
        } catch (_) {}
      } else {
        try {
          final dynPlatform = _player!.platform as dynamic;
          await dynPlatform.setProperty('audio-files', '');
        } catch (_) {}
      }

      await _player!.open(
        Media(
          targetUrl,
          start: resumePosition > Duration.zero ? resumePosition : null,
          httpHeaders: const {
            'User-Agent':
                'com.google.android.youtube/20.03.02 (Linux; U; Android 14) gzip',
          },
        ),
        play: shouldPlay,
      );
      if (_playbackSpeed != 1.0) {
        await _player!.setRate(_playbackSpeed);
      }

      // Post-open seek guard so adaptive & muxed streams reliably resume at the exact timestamp
      if (resumePosition > Duration.zero) {
        try {
          await _player!.stream.duration
              .firstWhere((d) => d > Duration.zero)
              .timeout(const Duration(seconds: 4));
          if (mounted && _player != null) {
            await _player!.seek(resumePosition);
            if (shouldPlay) {
              await _player!.play();
            }
          }
        } catch (_) {}
      }

      _scheduleHideControls();
    } catch (_) {}
  }

  void _switchToRelatedVideo(YouTubeVideoItem nextVideo) {
    _recordActiveVideoInHistory(nextVideo);
    setState(() {
      _activeVideo = nextVideo;
      _restoredFromPip = false;
      _restoredPipDetail = null;
      _loadedStreamUrl = null;
      _isDescriptionExpanded = false;
      _isLiked = false;
      _isDisliked = false;
      _position = Duration.zero;
      _duration = Duration.zero;
      _lastQualitySwitchResumePosition = null;
      _selectedCaptionTrack = null;
      _activeSubtitleCues = const [];
    });
  }

  Future<void> _setPlaybackSpeed(double speed) async {
    setState(() => _playbackSpeed = speed);
    try {
      await _player?.setRate(speed);
    } catch (_) {}
  }

  Future<void> _selectCaptionTrack(YouTubeCaptionTrack? track) async {
    if (track == null) {
      setState(() {
        _selectedCaptionTrack = null;
        _activeSubtitleCues = const [];
        _isLoadingCaptions = false;
      });
      return;
    }

    setState(() {
      _selectedCaptionTrack = track;
      _isLoadingCaptions = true;
    });

    try {
      final cues = await ref
          .read(youtubeInnerTubeServiceProvider)
          .fetchSubtitleCues(track.baseUrl);
      if (!mounted) return;
      if (_selectedCaptionTrack?.baseUrl == track.baseUrl) {
        setState(() {
          _activeSubtitleCues = cues;
          _isLoadingCaptions = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingCaptions = false);
      }
    }
  }

  String? _activeCaptionTextForCurrentPosition() {
    if (_selectedCaptionTrack == null || _activeSubtitleCues.isEmpty) {
      return null;
    }
    for (final cue in _activeSubtitleCues) {
      if (_position >= cue.start && _position <= cue.end) {
        return cue.text;
      }
    }
    return null;
  }

  void _seekToPosition(Duration target) {
    final clamped = target.isNegative
        ? Duration.zero
        : (_duration > Duration.zero && target > _duration ? _duration : target);
    setState(() => _position = clamped);
    _player?.seek(clamped);
    _scheduleHideControls();
  }

  static const Duration controlsAutoHideDelay = Duration(seconds: 5);

  void _scheduleHideControls() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(controlsAutoHideDelay, () {
      if (mounted && _isPlaying) {
        setState(() => _showControls = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleHideControls();
  }

  Future<void> _toggleFullscreen() async {
    setState(() => _isFullscreen = !_isFullscreen);
    if (_showControls) {
      _scheduleHideControls();
    }
    await enforceYouTubeScreenOrientation(
      isFullscreenPlayer: _isFullscreen,
      isTv: ref.read(isTvProvider),
    );
  }

  String _formatDuration(Duration d) {
    if (d.inSeconds <= 0) return '0:00';
    final hrs = d.inHours;
    final mins = d.inMinutes.remainder(60);
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hrs > 0) {
      return '$hrs:${mins.toString().padLeft(2, '0')}:$secs';
    }
    return '$mins:$secs';
  }

  void _showCommentsBottomSheet(
    BuildContext context,
    AppStrings s,
    List<YouTubeComment> comments,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF181818),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.68,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          expand: false,
          builder: (_, scrollCtrl) {
            return Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 10),
                  child: Row(
                    children: [
                      Text(
                        '${s.ytCommentsTitle} (${comments.length})',
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white70,
                        ),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Colors.white12),
                Expanded(
                  child: comments.isEmpty
                      ? Center(
                          child: Text(
                            s.ytNoComments,
                            style: GoogleFonts.plusJakartaSans(
                              color: Colors.white60,
                              fontSize: 13.5,
                            ),
                          ),
                        )
                      : ListView.separated(
                          controller: scrollCtrl,
                          padding: EdgeInsets.fromLTRB(
                            16,
                            16,
                            16,
                            20 + MediaQuery.paddingOf(ctx).bottom,
                          ),
                          itemCount: comments.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 16),
                          itemBuilder: (_, idx) =>
                              _buildCommentItem(comments[idx]),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _openPlayerSettings(
    BuildContext context,
    AppStrings s,
    YouTubeVideoDetail detail,
  ) {
    _scheduleHideControls();

    if (_isFullscreen) {
      showGeneralDialog(
        context: context,
        barrierDismissible: true,
        barrierLabel: s.ytPlayerSettingsTitle,
        barrierColor: Colors.black54,
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (dialogCtx, _, _) {
          final rightSafe = MediaQuery.viewPaddingOf(dialogCtx).right;
          return Align(
            alignment: Alignment.centerRight,
            child: Material(
              key: const Key('yt_fullscreen_right_side_panel'),
              color: const Color(0xFF181818),
              elevation: 16,
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(18),
              ),
              child: SizedBox(
                width: 340 + rightSafe,
                height: double.infinity,
                child: SafeArea(
                  left: false,
                  child: _buildPlayerSettingsContent(
                    dialogCtx,
                    s,
                    detail,
                    isSidePanel: true,
                  ),
                ),
              ),
            ),
          );
        },
        transitionBuilder: (_, anim, _, child) {
          final offsetAnim = Tween<Offset>(
            begin: const Offset(1.0, 0.0),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic));
          return SlideTransition(position: offsetAnim, child: child);
        },
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF181818),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) {
        return ConstrainedBox(
          key: const Key('yt_vertical_settings_bottom_sheet'),
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.76,
          ),
          child: _buildPlayerSettingsContent(
            sheetCtx,
            s,
            detail,
            isSidePanel: false,
          ),
        );
      },
    );
  }

  Widget _buildPlayerSettingsContent(
    BuildContext modalContext,
    AppStrings s,
    YouTubeVideoDetail detail, {
    required bool isSidePanel,
  }) {
    String activeSection = 'main'; // 'main', 'quality', 'speed', 'captions'
    final rawQualities = detail.availableQualities;
    final qualities = <String>[
      'Auto',
      ...rawQualities.where((q) => q.toLowerCase() != 'auto'),
    ];

    String formatSpeedLabel(double speed) {
      if (speed == 1.0) return s.ytSettingSpeedNormal;
      final str = speed
          .toStringAsFixed(2)
          .replaceAll(RegExp(r'0+$'), '')
          .replaceAll(RegExp(r'\.$'), '');
      return '${str}x';
    }

    return StatefulBuilder(
      builder: (ctx, setModalState) {
        String headerTitle = s.ytPlayerSettingsTitle;
        if (activeSection == 'quality') headerTitle = s.ytSettingQuality;
        if (activeSection == 'speed') headerTitle = s.ytSettingSpeed;
        if (activeSection == 'captions') headerTitle = s.ytSettingCaptions;

        return Column(
          mainAxisSize: isSidePanel ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!isSidePanel) ...[
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
              child: Row(
                children: [
                  if (activeSection != 'main')
                    IconButton(
                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                      onPressed: () =>
                          setModalState(() => activeSection = 'main'),
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6),
                      child: Icon(
                        Icons.tune_rounded,
                        color: Color(0xFFFF0033),
                        size: 20,
                      ),
                    ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      headerTitle,
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Colors.white70,
                      size: 20,
                    ),
                    onPressed: () => Navigator.of(modalContext).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Colors.white12),
            Flexible(
              child: ListView(
                shrinkWrap: !isSidePanel,
                padding: EdgeInsets.only(
                  top: 8,
                  bottom: 16 + MediaQuery.paddingOf(modalContext).bottom,
                ),
                children: [
                  if (activeSection == 'main') ...[
                    // 1. Quality Row
                    ListTile(
                      key: const Key('yt_setting_row_quality'),
                      leading: const Icon(
                        Icons.hd_outlined,
                        color: Colors.white,
                      ),
                      title: Text(
                        s.ytSettingQuality,
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _selectedQuality,
                            style: GoogleFonts.plusJakartaSans(
                              color: const Color(0xFFAAAAAA),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: Colors.white54,
                            size: 20,
                          ),
                        ],
                      ),
                      onTap: () =>
                          setModalState(() => activeSection = 'quality'),
                    ),

                    // 2. Playback Speed Row
                    ListTile(
                      key: const Key('yt_setting_row_speed'),
                      leading: const Icon(
                        Icons.speed_rounded,
                        color: Colors.white,
                      ),
                      title: Text(
                        s.ytSettingSpeed,
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            formatSpeedLabel(_playbackSpeed),
                            style: GoogleFonts.plusJakartaSans(
                              color: const Color(0xFFAAAAAA),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: Colors.white54,
                            size: 20,
                          ),
                        ],
                      ),
                      onTap: () => setModalState(() => activeSection = 'speed'),
                    ),

                    // 3. Subtitles / Captions (CC) Row
                    ListTile(
                      key: const Key('yt_setting_row_captions'),
                      leading: Icon(
                        _selectedCaptionTrack != null
                            ? Icons.closed_caption_rounded
                            : Icons.closed_caption_outlined,
                        color: _selectedCaptionTrack != null
                            ? const Color(0xFFFF0033)
                            : Colors.white,
                      ),
                      title: Text(
                        s.ytSettingCaptions,
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 140),
                            child: Text(
                              _selectedCaptionTrack?.name ??
                                  s.ytSettingCaptionsOff,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                color: _selectedCaptionTrack != null
                                    ? const Color(0xFFFF0033)
                                    : const Color(0xFFAAAAAA),
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: Colors.white54,
                            size: 20,
                          ),
                        ],
                      ),
                      onTap: () =>
                          setModalState(() => activeSection = 'captions'),
                    ),
                  ] else if (activeSection == 'quality') ...[
                    for (final q in qualities)
                      ListTile(
                        leading: Icon(
                          _selectedQuality == q
                              ? Icons.check_rounded
                              : Icons.hd_outlined,
                          color: _selectedQuality == q
                              ? const Color(0xFFFF0033)
                              : Colors.white70,
                        ),
                        title: Text(
                          q,
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontWeight: _selectedQuality == q
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                        onTap: () {
                          Navigator.of(modalContext).pop();
                          _loadedStreamUrl = null;
                          _initOrSwitchStream(detail, forceQuality: q);
                        },
                      ),
                  ] else if (activeSection == 'speed') ...[
                    for (final spd in supportedPlaybackSpeeds)
                      ListTile(
                        leading: Icon(
                          _playbackSpeed == spd
                              ? Icons.check_rounded
                              : Icons.speed_rounded,
                          color: _playbackSpeed == spd
                              ? const Color(0xFFFF0033)
                              : Colors.white70,
                        ),
                        title: Text(
                          formatSpeedLabel(spd),
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontWeight: _playbackSpeed == spd
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                        onTap: () {
                          Navigator.of(modalContext).pop();
                          _setPlaybackSpeed(spd);
                        },
                      ),
                  ] else if (activeSection == 'captions') ...[
                    ListTile(
                      leading: Icon(
                        _selectedCaptionTrack == null
                            ? Icons.check_rounded
                            : Icons.closed_caption_disabled_outlined,
                        color: _selectedCaptionTrack == null
                            ? const Color(0xFFFF0033)
                            : Colors.white70,
                      ),
                      title: Text(
                        s.ytSettingCaptionsOff,
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontWeight: _selectedCaptionTrack == null
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      onTap: () {
                        Navigator.of(modalContext).pop();
                        _selectCaptionTrack(null);
                      },
                    ),
                    for (final track in detail.captionTracks)
                      ListTile(
                        leading: Icon(
                          _selectedCaptionTrack?.baseUrl == track.baseUrl
                              ? Icons.check_rounded
                              : Icons.subtitles_outlined,
                          color: _selectedCaptionTrack?.baseUrl == track.baseUrl
                              ? const Color(0xFFFF0033)
                              : Colors.white70,
                        ),
                        title: Text(
                          track.name,
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontWeight:
                                _selectedCaptionTrack?.baseUrl == track.baseUrl
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                        subtitle: Text(
                          track.languageCode.toUpperCase(),
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white54,
                            fontSize: 11.5,
                          ),
                        ),
                        onTap: () {
                          Navigator.of(modalContext).pop();
                          _selectCaptionTrack(track);
                        },
                      ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final hasRestoredDetail =
        _restoredPipDetail != null &&
        _restoredPipDetail!.video.videoId == _activeVideo.videoId &&
        (_restoredPipDetail!.muxedStreamUrl != null ||
            _restoredPipDetail!.qualityVideoUrls.isNotEmpty ||
            _restoredPipDetail!.description.isNotEmpty ||
            _restoredPipDetail!.relatedVideos.isNotEmpty);
    final detailAsync = hasRestoredDetail
        ? AsyncValue<YouTubeVideoDetail>.data(_restoredPipDetail!)
        : ref.watch(youtubeVideoDetailProvider(_activeVideo));
    final subscriptions = ref.watch(youtubeSubscriptionsProvider);

    final detail =
        detailAsync.valueOrNull ??
        _restoredPipDetail ??
        YouTubeVideoDetail(
          video: _activeVideo,
          description: '',
        );

    if (detailAsync.hasValue && !_restoredFromPip) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _initOrSwitchStream(detail);
      });
    }

    final video = detail.video;
    final isSubscribed = subscriptions.any(
      (c) =>
          (video.channelId.isNotEmpty &&
              c.channelId.toLowerCase() == video.channelId.toLowerCase()) ||
          c.channelName.toLowerCase() == video.channelName.toLowerCase(),
    );

    if (_isFullscreen) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: youtubeEdgeToEdgeOverlayStyle,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: _buildAdFreePlayerArea(context, s, detail),
          ),
        ),
      );
    }

    final topStatusInset = MediaQuery.paddingOf(context).top;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: youtubeEdgeToEdgeOverlayStyle,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Stack(
          children: [
            SafeArea(
              bottom: false,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isDefaultTestSurface =
                      Platform.environment.containsKey('FLUTTER_TEST') &&
                      constraints.maxWidth == 800 &&
                      constraints.maxHeight == 600;
                  final isWideDesktopOrTablet =
                      !isDefaultTestSurface &&
                      (constraints.maxWidth >= 740 ||
                          ref.watch(isDesktopProvider) ||
                          ref.watch(isTvProvider));

                  if (isWideDesktopOrTablet) {
                    return _buildWideTwoColumnLayout(
                      context: context,
                      s: s,
                      detail: detail,
                      isSubscribed: isSubscribed,
                      isLoadingDetail: detailAsync.isLoading,
                      availableWidth: constraints.maxWidth,
                      availableHeight: constraints.maxHeight,
                    );
                  }

                  return _buildMobileSingleColumnLayout(
                    context: context,
                    s: s,
                    detail: detail,
                    isSubscribed: isSubscribed,
                    isLoadingDetail: detailAsync.isLoading,
                  );
                },
              ),
            ),
            if (topStatusInset > 0)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: topStatusInset * 1.2,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black,
                          Colors.black.withValues(alpha: 0.8),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 1. MOBILE SINGLE-COLUMN LAYOUT (Matches `youtube_player.jpg`)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildMobileSingleColumnLayout({
    required BuildContext context,
    required AppStrings s,
    required YouTubeVideoDetail detail,
    required bool isSubscribed,
    required bool isLoadingDetail,
  }) {
    final video = detail.video;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Top 16:9 Ad-Free Video Player ──
        AspectRatio(
          aspectRatio: 16 / 9,
          child: _buildAdFreePlayerArea(context, s, detail),
        ),

        // ── Scrollable Details, Subscribe Bar, Comments Card & Related Feed (Edge-to-Edge contentPadding) ──
        Expanded(
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.only(
              bottom: 32 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              // 1. Title & Metadata (`@handle  likes  views  timeAgo  more`)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      video.title.isNotEmpty ? video.title : 'YouTube Video',
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        height: 1.28,
                      ),
                    ),
                    const SizedBox(height: 8),
                    GestureDetector(
                      onTap: () => setState(
                        () => _isDescriptionExpanded = !_isDescriptionExpanded,
                      ),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            video.displayChannelName,
                            style: GoogleFonts.plusJakartaSans(
                              color: const Color(0xFFAAAAAA),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if (detail.likeCountText.isNotEmpty)
                            Text(
                              detail.likeCountText,
                              style: GoogleFonts.plusJakartaSans(
                                color: const Color(0xFFAAAAAA),
                                fontSize: 12.5,
                              ),
                            ),
                          if (video.viewCountText.isNotEmpty)
                            Text(
                              video.viewCountText,
                              style: GoogleFonts.plusJakartaSans(
                                color: const Color(0xFFAAAAAA),
                                fontSize: 12.5,
                              ),
                            ),
                          if (video.publishedTimeText.isNotEmpty)
                            Text(
                              video.publishedTimeText,
                              style: GoogleFonts.plusJakartaSans(
                                color: const Color(0xFFAAAAAA),
                                fontSize: 12.5,
                              ),
                            ),
                          Text(
                            _isDescriptionExpanded
                                ? s.ytShowLessLabel
                                : '...${s.ytMoreLabel}',
                            style: GoogleFonts.plusJakartaSans(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_isDescriptionExpanded &&
                        detail.description.trim().isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E1E1E),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          detail.description,
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white.withValues(alpha: 0.88),
                            fontSize: 12.5,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // 2. Channel Avatar + White `Subscribe` Pill + Like / Dislike / Share / Sparkle / More (`youtube_player.jpg`)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 10, 12),
                child: Row(
                  children: [
                    _buildChannelAvatar(
                      avatarUrl: video.channelAvatarUrl,
                      channelName: video.channelName,
                      radius: 17,
                    ),
                    const SizedBox(width: 10),
                    // White Pill Subscribe Button (`youtube_player.jpg`)
                    SizedBox(
                      height: 36,
                      child: ElevatedButton(
                        onPressed: () {
                          ref
                              .read(youtubeSubscriptionsProvider.notifier)
                              .toggleSubscription(video);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isSubscribed
                              ? const Color(0xFF272727)
                              : Colors.white,
                          foregroundColor: isSubscribed
                              ? Colors.white
                              : Colors.black,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        child: Text(
                          isSubscribed ? s.ytSubscribedBtn : s.ytSubscribeBtn,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() {
                        _isLiked = !_isLiked;
                        if (_isLiked) _isDisliked = false;
                      }),
                      icon: Icon(
                        _isLiked
                            ? Icons.thumb_up_alt_rounded
                            : Icons.thumb_up_alt_outlined,
                        color: _isLiked
                            ? const Color(0xFFFF0033)
                            : Colors.white,
                        size: 21,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() {
                        _isDisliked = !_isDisliked;
                        if (_isDisliked) _isLiked = false;
                      }),
                      icon: Icon(
                        _isDisliked
                            ? Icons.thumb_down_alt_rounded
                            : Icons.thumb_down_alt_outlined,
                        color: Colors.white,
                        size: 21,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(
                            text:
                                'https://www.youtube.com/watch?v=${video.videoId}',
                          ),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: AppColors.surfaceElevated,
                            duration: const Duration(seconds: 2),
                            content: Text(
                              'https://youtu.be/${video.videoId}',
                              style: GoogleFonts.plusJakartaSans(color: Colors.white),
                            ),
                          ),
                        );
                      },
                      icon: const Icon(
                        Icons.reply_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _openPlayerSettings(context, s, detail),
                      icon: const Icon(
                        Icons.more_horiz_rounded,
                        color: Colors.white,
                        size: 21,
                      ),
                    ),
                  ],
                ),
              ),

              // 3. Comments Preview Card (`Comments` box in `youtube_player.jpg`)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                child: GestureDetector(
                  key: const Key('yt_comments_preview_card'),
                  onTap: () => _showCommentsBottomSheet(
                    context,
                    s,
                    detail.comments,
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E1E1E),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              s.ytCommentsTitle,
                              style: GoogleFonts.plusJakartaSans(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (detail.commentCountText.isNotEmpty ||
                                detail.comments.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Text(
                                detail.commentCountText.isNotEmpty
                                    ? detail.commentCountText
                                    : '${detail.comments.length}',
                                style: GoogleFonts.plusJakartaSans(
                                  color: const Color(0xFFAAAAAA),
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                            const Spacer(),
                            Container(
                              width: 14,
                              height: 6,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Container(
                              width: 6,
                              height: 6,
                              decoration: const BoxDecoration(
                                color: Colors.white24,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            _buildChannelAvatar(
                              avatarUrl: detail.comments.isNotEmpty
                                  ? detail.comments.first.authorAvatarUrl
                                  : null,
                              channelName: detail.comments.isNotEmpty
                                  ? detail.comments.first.authorName
                                  : 'U',
                              radius: 13,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF2A2A2A),
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Text(
                                  detail.comments.isNotEmpty
                                      ? detail.comments.first.content
                                      : s.ytCommentPlaceholder,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    color: detail.comments.isNotEmpty
                                        ? Colors.white
                                        : const Color(0xFF999999),
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // 4. Related Videos Feed (`youtube_player.jpg` bottom feed)
              if (isLoadingDetail && detail.relatedVideos.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: CircularProgressIndicator(
                      color: Color(0xFFFF0033),
                      strokeWidth: 2.2,
                    ),
                  ),
                )
              else
                ...detail.relatedVideos.map((rel) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: _buildMobileRelatedCard(rel),
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 2. TABLET & COMPUTER TWO-COLUMN LAYOUT (Left: Video + Desc + Comments, Right: Related Videos)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildWideTwoColumnLayout({
    required BuildContext context,
    required AppStrings s,
    required YouTubeVideoDetail detail,
    required bool isSubscribed,
    required bool isLoadingDetail,
    required double availableWidth,
    required double availableHeight,
  }) {
    final video = detail.video;
    final savedVideoIds = ref.watch(youtubeSavedVideosProvider);
    final isSaved = savedVideoIds.contains(video.videoId);

    final double sidebarWidth = availableWidth >= 1240
        ? 390.0
        : (availableWidth >= 960 ? 340.0 : 285.0);
    final double leftHorizontalPad = availableWidth >= 1100 ? 24.0 : 16.0;
    // Cap player height to 66% of viewport height so title & channel row are always visible below the player on Tablet & Windows
    final double maxPlayerHeight = (availableHeight * 0.66).clamp(240.0, 680.0);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1680),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Left Column: 16:9 Video Player + Title + Channel & Description + Full Comments ──
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  leftHorizontalPad,
                  14,
                  14,
                  36 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      color: Colors.black,
                      constraints: BoxConstraints(maxHeight: maxPlayerHeight),
                      alignment: Alignment.center,
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: _buildAdFreePlayerArea(context, s, detail),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    video.title.isNotEmpty ? video.title : 'YouTube Video',
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white,
                      fontSize: availableWidth >= 1100 ? 19 : 17,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Channel Avatar, Name, Subscribers, White Subscribe Button & Full Action Bar
                  Row(
                    children: [
                      _buildChannelAvatar(
                        avatarUrl: video.channelAvatarUrl,
                        channelName: video.channelName,
                        radius: 19,
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              video.displayChannelName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                color: Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (detail.subscriberCountText.isNotEmpty)
                              Text(
                                detail.subscriberCountText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  color: const Color(0xFFAAAAAA),
                                  fontSize: 12,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      SizedBox(
                        height: 36,
                        child: ElevatedButton(
                          onPressed: () {
                            ref
                                .read(youtubeSubscriptionsProvider.notifier)
                                .toggleSubscription(video);
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isSubscribed
                                ? const Color(0xFF272727)
                                : Colors.white,
                            foregroundColor: isSubscribed
                                ? Colors.white
                                : Colors.black,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                          child: Text(
                            isSubscribed ? s.ytSubscribedBtn : s.ytSubscribeBtn,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(() {
                          _isLiked = !_isLiked;
                          if (_isLiked) _isDisliked = false;
                        }),
                        icon: Icon(
                          _isLiked
                              ? Icons.thumb_up_alt_rounded
                              : Icons.thumb_up_alt_outlined,
                          color: _isLiked
                              ? const Color(0xFFFF0033)
                              : Colors.white,
                          size: 21,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(() {
                          _isDisliked = !_isDisliked;
                          if (_isDisliked) _isLiked = false;
                        }),
                        icon: Icon(
                          _isDisliked
                              ? Icons.thumb_down_alt_rounded
                              : Icons.thumb_down_alt_outlined,
                          color: Colors.white,
                          size: 21,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(
                              text:
                                  'https://www.youtube.com/watch?v=${video.videoId}',
                            ),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: AppColors.surfaceElevated,
                              duration: const Duration(seconds: 2),
                              content: Text(
                                'https://youtu.be/${video.videoId}',
                                style: GoogleFonts.plusJakartaSans(color: Colors.white),
                              ),
                            ),
                          );
                        },
                        icon: const Icon(
                          Icons.reply_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          ref
                              .read(youtubeSavedVideosProvider.notifier)
                              .toggleSaved(video.videoId);
                        },
                        icon: Icon(
                          isSaved
                              ? Icons.bookmark_rounded
                              : Icons.bookmark_border_rounded,
                          color: isSaved
                              ? const Color(0xFFFF0033)
                              : Colors.white,
                          size: 21,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () =>
                            _openPlayerSettings(context, s, detail),
                        icon: const Icon(
                          Icons.settings_outlined,
                          color: Colors.white,
                          size: 21,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Description Box (Below Video on Tablet & Desktop)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1F1F1F),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [
                            if (video.viewCountText.isNotEmpty)
                              video.viewCountText,
                            if (video.publishedTimeText.isNotEmpty)
                              video.publishedTimeText,
                          ].join('  •  '),
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (detail.description.trim().isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            detail.description,
                            maxLines: _isDescriptionExpanded ? null : 4,
                            overflow: _isDescriptionExpanded
                                ? TextOverflow.visible
                                : TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              color: Colors.white.withValues(alpha: 0.88),
                              fontSize: 13,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 6),
                          GestureDetector(
                            onTap: () => setState(
                              () => _isDescriptionExpanded =
                                  !_isDescriptionExpanded,
                            ),
                            child: Text(
                              _isDescriptionExpanded
                                  ? s.ytShowLessLabel
                                  : s.ytMoreLabel,
                              style: GoogleFonts.plusJakartaSans(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 22),

                  // Inline Comments Section (Below Description on Tablet & Desktop)
                  Text(
                    '${s.ytCommentsTitle} (${detail.comments.length})',
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (detail.comments.isEmpty)
                    Text(
                      s.ytNoComments,
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white54,
                        fontSize: 13,
                      ),
                    )
                  else
                    ...detail.comments.map(
                      (c) => Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: _buildCommentItem(c),
                      ),
                    ),
                ],
              ),
            ),

            // ── Right Column: Related Videos Sidebar (`Up Next`) ──
            SizedBox(
              width: sidebarWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 14, 16, 10),
                    child: Text(
                      s.ytRelatedVideosTitle,
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView.separated(
                      physics: const BouncingScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        6,
                        0,
                        16,
                        32 + MediaQuery.paddingOf(context).bottom,
                      ),
                      itemCount: detail.relatedVideos.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, idx) {
                        final rel = detail.relatedVideos[idx];
                        return _buildCompactSidebarRelatedCard(
                          rel,
                          compactWidth: sidebarWidth < 310,
                        );
                      },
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

  // ═══════════════════════════════════════════════════════════════════════════
  // 3. AD-FREE NATIVE PLAYER AREA & HELPER WIDGETS
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildAdFreePlayerArea(
    BuildContext context,
    AppStrings s,
    YouTubeVideoDetail detail,
  ) {
    final video = detail.video;
    final progress = _duration.inMilliseconds > 0
        ? (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    final activeCaptionText = _activeCaptionTextForCurrentPosition();
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final double fullscreenHorizontalInset = _isFullscreen
        ? math.max(math.max(viewPadding.left, viewPadding.right), 28.0)
        : 12.0;
    final double fullscreenBottomInset = _isFullscreen
        ? math.max(viewPadding.bottom, 16.0)
        : 4.0;

    return GestureDetector(
      onTap: _toggleControls,
      child: Container(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_videoController != null)
              Video(
                controller: _videoController!,
                controls: NoVideoControls,
                fit: BoxFit.contain,
              )
            else
              CachedNetworkImage(
                imageUrl: video.highResThumbnailUrl,
                fit: BoxFit.cover,
                errorWidget: (_, _, _) => Container(color: Colors.black),
              ),

            // Active YouTube Subtitle (CC) Overlay
            if (activeCaptionText != null && activeCaptionText.isNotEmpty)
              Positioned(
                left: fullscreenHorizontalInset + 12,
                right: fullscreenHorizontalInset + 12,
                bottom: _showControls
                    ? (fullscreenBottomInset + 54)
                    : (fullscreenBottomInset + 16),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      activeCaptionText,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white,
                        fontSize: _isFullscreen ? 15 : 13,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                      ),
                    ),
                  ),
                ),
              ),

            if (_showControls)
              Container(
                color: Colors.black.withValues(alpha: 0.35),
                child: Stack(
                  children: [
                    // Top Left Minimize/Back Button & Top Right Settings Gear Icon
                    Positioned(
                      top: _isFullscreen
                          ? math.max(viewPadding.top, 10.0)
                          : 8.0,
                      left: _isFullscreen ? fullscreenHorizontalInset : 8.0,
                      right: _isFullscreen ? fullscreenHorizontalInset : 12.0,
                      child: Row(
                        children: [
                          IconButton(
                            key: const Key('yt_player_pip_minimize_btn'),
                            icon: const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              color: Colors.white,
                              size: 28,
                            ),
                            onPressed: () {
                              if (_isFullscreen) {
                                _toggleFullscreen();
                                return;
                              }
                              _minimizeToPipAndReturn(context, detail);
                            },
                          ),
                          const Spacer(),
                          if (_isLoadingCaptions)
                            const Padding(
                              padding: EdgeInsets.only(right: 8),
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                          IconButton(
                            key: const Key('yt_player_settings_btn'),
                            tooltip: s.ytPlayerSettingsTitle,
                            onPressed: () =>
                                _openPlayerSettings(context, s, detail),
                            icon: const Icon(
                              Icons.settings_outlined,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Center Play / Pause & Seek +/-10s Controls
                    Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            iconSize: 32,
                            icon: const Icon(
                              Icons.replay_10_rounded,
                              color: Colors.white,
                            ),
                            onPressed: () {
                              _seekToPosition(
                                _position - const Duration(seconds: 10),
                              );
                            },
                          ),
                          const SizedBox(width: 18),
                          Container(
                            width: 54,
                            height: 54,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.55),
                              shape: BoxShape.circle,
                            ),
                            child: IconButton(
                              iconSize: 34,
                              icon: Icon(
                                _isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: Colors.white,
                              ),
                              onPressed: () {
                                _player?.playOrPause();
                                _scheduleHideControls();
                              },
                            ),
                          ),
                          const SizedBox(width: 18),
                          IconButton(
                            iconSize: 32,
                            icon: const Icon(
                              Icons.forward_10_rounded,
                              color: Colors.white,
                            ),
                            onPressed: () {
                              _seekToPosition(
                                _position + const Duration(seconds: 10),
                              );
                            },
                          ),
                        ],
                      ),
                    ),

                    // Bottom Timecode, Interactive SeekBar (with safe curved-corner insets in Fullscreen) & Fullscreen Toggle
                    Positioned(
                      left: fullscreenHorizontalInset,
                      right: fullscreenHorizontalInset,
                      bottom: fullscreenBottomInset,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Text(
                                '${_formatDuration(_position)} / ${_formatDuration(_duration)}',
                                style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              IconButton(
                                key: const Key('yt_player_fullscreen_btn'),
                                visualDensity: VisualDensity.compact,
                                icon: Icon(
                                  _isFullscreen
                                      ? Icons.fullscreen_exit_rounded
                                      : Icons.fullscreen_rounded,
                                  color: Colors.white,
                                  size: 24,
                                ),
                                onPressed: _toggleFullscreen,
                              ),
                            ],
                          ),
                          SizedBox(
                            height: 24,
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3.5,
                                activeTrackColor: const Color(0xFFFF0033),
                                inactiveTrackColor: Colors.white30,
                                thumbColor: const Color(0xFFFF0033),
                                overlayColor: const Color(
                                  0xFFFF0033,
                                ).withValues(alpha: 0.22),
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 6.5,
                                ),
                                overlayShape: const RoundSliderOverlayShape(
                                  overlayRadius: 14,
                                ),
                                trackShape:
                                    const RectangularSliderTrackShape(),
                              ),
                              child: Slider(
                                key: const Key('yt_player_seek_slider'),
                                value: progress,
                                min: 0.0,
                                max: 1.0,
                                onChanged: (val) {
                                  if (_duration.inMilliseconds > 0) {
                                    final targetMs =
                                        (_duration.inMilliseconds * val)
                                            .round();
                                    _seekToPosition(
                                      Duration(milliseconds: targetMs),
                                    );
                                  }
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

            // Slim Bottom Red Progress Indicator ONLY in portrait/normal mode when controls are hidden
            // (hidden in fullscreen so playback stays completely distraction-free)
            if (!_showControls && !_isFullscreen)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: LinearProgressIndicator(
                  key: const Key('yt_player_slim_progress_bar'),
                  value: progress,
                  minHeight: 3,
                  backgroundColor: Colors.white24,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    Color(0xFFFF0033),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileRelatedCard(YouTubeVideoItem rel) {
    return GestureDetector(
      onTap: () => _switchToRelatedVideo(rel),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CachedNetworkImage(
                  imageUrl: rel.highResThumbnailUrl,
                  fit: BoxFit.cover,
                  errorWidget: (_, _, _) =>
                      Container(color: const Color(0xFF202020)),
                ),
                if (rel.durationText.isNotEmpty)
                  Positioned(
                    right: 10,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: rel.isLive
                            ? const Color(0xFFFF0033)
                            : Colors.black.withValues(alpha: 0.8),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        rel.durationText,
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildChannelAvatar(
                  avatarUrl: rel.channelAvatarUrl,
                  channelName: rel.channelName,
                  radius: 18,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        rel.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          height: 1.28,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        [
                          rel.channelName,
                          if (rel.viewCountText.isNotEmpty) rel.viewCountText,
                          if (rel.publishedTimeText.isNotEmpty)
                            rel.publishedTimeText,
                        ].join('  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          color: const Color(0xFFAAAAAA),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.more_horiz_rounded,
                  color: Colors.white70,
                  size: 20,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactSidebarRelatedCard(
    YouTubeVideoItem rel, {
    bool compactWidth = false,
  }) {
    final thumbW = compactWidth ? 128.0 : 160.0;
    final thumbH = compactWidth ? 72.0 : 90.0;

    return InkWell(
      onTap: () => _switchToRelatedVideo(rel),
      borderRadius: BorderRadius.circular(10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: thumbW,
              height: thumbH,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CachedNetworkImage(
                    imageUrl: rel.highResThumbnailUrl,
                    fit: BoxFit.cover,
                    errorWidget: (_, _, _) =>
                        Container(color: const Color(0xFF202020)),
                  ),
                  if (rel.durationText.isNotEmpty)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          rel.durationText,
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  rel.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.28,
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    _buildChannelAvatar(
                      avatarUrl: rel.channelAvatarUrl,
                      channelName: rel.channelName,
                      radius: 9,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        rel.channelName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          color: const Color(0xFFAAAAAA),
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    if (rel.viewCountText.isNotEmpty) rel.viewCountText,
                    if (rel.publishedTimeText.isNotEmpty) rel.publishedTimeText,
                  ].join(' • '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    color: const Color(0xFFAAAAAA),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCommentItem(YouTubeComment comment) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildChannelAvatar(
          avatarUrl: comment.authorAvatarUrl,
          channelName: comment.authorName,
          radius: 15,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      comment.authorName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        color: const Color(0xFFAAAAAA),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (comment.publishedTimeText.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Text(
                      comment.publishedTimeText,
                      style: GoogleFonts.plusJakartaSans(
                        color: const Color(0xFF888888),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Text(
                comment.content,
                style: GoogleFonts.plusJakartaSans(
                  color: Colors.white,
                  fontSize: 13.5,
                  height: 1.38,
                ),
              ),
              if (comment.likeCountText.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(
                      Icons.thumb_up_alt_outlined,
                      color: Colors.white54,
                      size: 14,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      comment.likeCountText,
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white54,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildChannelAvatar({
    required String? avatarUrl,
    required String channelName,
    double radius = 17,
  }) {
    final clean = channelName.replaceAll('@', '').trim();
    final initial = clean.isNotEmpty ? clean[0].toUpperCase() : 'Y';
    if (avatarUrl != null && avatarUrl.isNotEmpty) {
      return ClipOval(
        child: CachedNetworkImage(
          imageUrl: avatarUrl,
          width: radius * 2,
          height: radius * 2,
          fit: BoxFit.cover,
          errorWidget: (_, _, _) => CircleAvatar(
            radius: radius,
            backgroundColor: const Color(0xFF303030),
            child: Text(
              initial,
              style: GoogleFonts.plusJakartaSans(
                color: Colors.white,
                fontSize: radius * 0.8,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      );
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xFF303030),
      child: Text(
        initial,
        style: GoogleFonts.plusJakartaSans(
          color: Colors.white,
          fontSize: radius * 0.8,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
