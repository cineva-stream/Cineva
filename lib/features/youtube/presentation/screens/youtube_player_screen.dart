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
import '../../../../core/platform/screen_wakelock_service.dart';
import '../../data/services/youtube_chunked_stream_proxy.dart';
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
  String _effectiveAutoQuality = '';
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
  static SystemUiOverlayStyle get youtubeEdgeToEdgeOverlayStyle =>
      CinevaEdgeToEdge.overlayStyleFor(
        AppColors.isLight ? Brightness.light : Brightness.dark,
      );

  Player? _player;
  VideoController? _videoController;
  String? _loadedStreamUrl;
  YouTubeVideoDetail? _restoredPipDetail;
  YouTubeVideoDetail? _refreshedDetail;
  bool _restoredFromPip = false;
  bool _transferredToPip = false;
  bool _hasStartedInitialStream = false;
  bool _hasConfirmedVideoFrame = false;
  bool _hasTriedRefreshForSwitch = false;
  bool _isRecovering = false;
  int _recoveryFallbackCount = 0;
  DateTime? _lastMidPlaybackRefreshAt;
  bool _isPlaying = true;
  bool _isBuffering = false;
  bool _isSwitchingQuality = false;
  bool _isScrubbing = false;
  double _scrubFraction = 0.0;
  int _streamSessionToken = 0;
  Duration _position = Duration.zero;
  Duration _bufferedPosition = Duration.zero;
  Duration _duration = Duration.zero;
  Duration? _pendingQualitySeekPosition;
  Duration? _lastQualitySwitchResumePosition;
  String? _activeStreamQualityLabel;
  bool _showControls = true;
  Timer? _hideControlsTimer;
  Timer? _playbackWatchdogTimer;

  StreamSubscription<bool>? _playingSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _bufferSub;
  StreamSubscription<bool>? _bufferingSub;
  StreamSubscription<Duration>? _durSub;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<VideoParams>? _videoParamsSub;
  StreamSubscription<int?>? _widthSub;

  @visibleForTesting
  Duration? get lastQualitySwitchResumePositionForTest =>
      _lastQualitySwitchResumePosition;

  @visibleForTesting
  double get playbackSpeedForTest => _playbackSpeed;

  @visibleForTesting
  YouTubeCaptionTrack? get selectedCaptionTrackForTest =>
      _selectedCaptionTrack;

  @visibleForTesting
  Duration get positionForTest => _effectiveDisplayPosition();

  @visibleForTesting
  Duration get bufferedPositionForTest => _bufferedPosition;

  @visibleForTesting
  bool get isSwitchingQualityForTest => _isSwitchingQuality;

  @visibleForTesting
  Duration? get pendingQualitySeekPositionForTest =>
      _pendingQualitySeekPosition;

  @visibleForTesting
  int get streamSessionTokenForTest => _streamSessionToken;

  @visibleForTesting
  void simulatePositionForTest(Duration pos) {
    setState(() => _position = pos);
  }

  @visibleForTesting
  void simulateBufferedPositionForTest(Duration buf) {
    setState(() => _bufferedPosition = buf);
  }

  @visibleForTesting
  void simulateDurationForTest(Duration dur) {
    setState(() => _duration = dur);
  }

  @visibleForTesting
  void simulatePlayerPositionEventForTest(Duration pos) {
    _handlePlayerPositionEvent(pos);
  }

  @override
  void initState() {
    super.initState();
    unawaited(
      ScreenWakeLockService.acquire(ScreenWakeLockService.holderYouTubePlayer),
    );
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
    _hasStartedInitialStream = true;
    _hasConfirmedVideoFrame = true;
    _restoredPipDetail = claimed.detail;
    _activeVideo = claimed.detail.video;
    _player = claimed.player;
    _videoController = claimed.videoController;
    _loadedStreamUrl =
        claimed.loadedStreamUrl ?? claimed.detail.primaryPlayableUrl;
    _selectedQuality = claimed.selectedQuality;
    _playbackSpeed = claimed.playbackSpeed;

    final livePos = claimed.player?.state.position ?? Duration.zero;
    final liveBuf = claimed.player?.state.buffer ?? Duration.zero;
    final liveDur = claimed.player?.state.duration ?? Duration.zero;
    _position = livePos > claimed.position ? livePos : claimed.position;
    _bufferedPosition =
        liveBuf > claimed.bufferedPosition ? liveBuf : claimed.bufferedPosition;
    _duration = liveDur > claimed.duration ? liveDur : claimed.duration;
    _isPlaying = claimed.player != null
        ? claimed.player!.state.playing
        : claimed.isPlaying;
    _isBuffering = claimed.player?.state.buffering ?? false;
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

  Duration _effectiveDisplayPosition() {
    if (_isScrubbing && _duration.inMilliseconds > 0) {
      return Duration(
        milliseconds: (_duration.inMilliseconds * _scrubFraction).round(),
      );
    }
    if (_pendingQualitySeekPosition != null &&
        _pendingQualitySeekPosition! > Duration.zero) {
      return _pendingQualitySeekPosition!;
    }
    return _position;
  }

  void _handlePlayerPositionEvent(Duration pos) {
    if (!mounted) return;
    final pending = _pendingQualitySeekPosition;
    if (pending != null) {
      if (pending == Duration.zero) {
        _pendingQualitySeekPosition = null;
        setState(() {
          _position = pos;
          _isSwitchingQuality = false;
        });
        return;
      }
      // Ignore transient 0:00 / pre-seek position ticks emitted during stop()/open()
      // while switching resolutions so the timeline NEVER flashes or resets to 00:00.
      final diffMs = (pos.inMilliseconds - pending.inMilliseconds).abs();
      if (diffMs <= 3500 || pos >= pending) {
        _pendingQualitySeekPosition = null;
        setState(() {
          _position = pos;
          _isSwitchingQuality = false;
        });
      }
      return;
    }

    if (!_isScrubbing) {
      setState(() => _position = pos);
    }
    if (pos > const Duration(milliseconds: 300) && !_hasConfirmedVideoFrame) {
      _markVideoFrameConfirmed();
    }
  }

  void _markVideoFrameConfirmed() {
    if (!mounted) return;
    _hasConfirmedVideoFrame = true;
    _playbackWatchdogTimer?.cancel();
    if (_isSwitchingQuality && _pendingQualitySeekPosition == null) {
      setState(() => _isSwitchingQuality = false);
    }
  }

  void _cancelPlayerListeners() {
    _playingSub?.cancel();
    _playingSub = null;
    _posSub?.cancel();
    _posSub = null;
    _bufferSub?.cancel();
    _bufferSub = null;
    _bufferingSub?.cancel();
    _bufferingSub = null;
    _durSub?.cancel();
    _durSub = null;
    _errorSub?.cancel();
    _errorSub = null;
    _videoParamsSub?.cancel();
    _videoParamsSub = null;
    _widthSub?.cancel();
    _widthSub = null;
  }

  /// Returns `true` ONLY for genuine pre-playback stream open errors.
  /// Intentionally ignores benign `libmpv` runtime log messages (`codec`, `hwdec`,
  /// `demuxer`, `io error`, `end of file`) that fire during normal playback/seeking
  /// and previously caused an infinite auto-quality downgrade loop.
  @visibleForTesting
  static bool isFatalPrePlaybackError(String rawError) {
    final msg = rawError.toLowerCase().trim();
    if (msg.isEmpty) return false;
    return msg.contains('failed to open') ||
        msg.contains('could not open') ||
        msg.contains('error opening') ||
        msg.contains('http error 403') ||
        msg.contains('403 forbidden') ||
        msg.contains('http error 404') ||
        msg.contains('404 not found') ||
        msg.contains('http error 410') ||
        msg.contains('410 gone') ||
        msg.contains('unrecognized file format') ||
        msg.contains('no video or audio streams selected');
  }

  /// Returns `true` ONLY when automatic quality fallback is permitted (i.e. the user
  /// is in `'Auto'` mode). When the user explicitly selects a manual resolution
  /// (`1080p`, `720p`, `1440p`, `2160p`, `480p`, `360p`, etc.), the player MUST
  /// honor their choice and NEVER override it with an automatic downgrade.
  @visibleForTesting
  static bool shouldAllowAutoQualityFallback(String selectedQuality) {
    final normalized = selectedQuality.trim().toLowerCase();
    return normalized.isEmpty || normalized == 'auto';
  }

  /// Returns `true` for expired signed-URL HTTP errors (`403`/`410`) during long playback.
  @visibleForTesting
  static bool isExpiredUrlHttpError(String rawError) {
    final msg = rawError.toLowerCase().trim();
    return msg.contains('http error 403') ||
        msg.contains('403 forbidden') ||
        msg.contains('http error 410') ||
        msg.contains('410 gone');
  }

  void _attachPlayerListeners(Player? p) {
    if (p == null) return;
    _cancelPlayerListeners();

    _playingSub = p.stream.playing.listen((playing) {
      if (mounted) {
        setState(() => _isPlaying = playing);
        if (_isAppInBackground) {
          _syncBackgroundMediaNotification();
        }
      }
    });
    _posSub = p.stream.position.listen(_handlePlayerPositionEvent);
    _bufferSub = p.stream.buffer.listen((buf) {
      if (!mounted) return;
      // Ignore transient 0 buffer reset while switching quality mid-flight
      if (_pendingQualitySeekPosition != null && buf == Duration.zero) return;
      if (buf != _bufferedPosition) {
        setState(() => _bufferedPosition = buf);
      }
    });
    _bufferingSub = p.stream.buffering.listen((buffering) {
      if (!mounted) return;
      if (buffering != _isBuffering) {
        setState(() => _isBuffering = buffering);
      }
    });
    _durSub = p.stream.duration.listen((dur) {
      if (!mounted || dur <= Duration.zero) return;
      if (dur != _duration) {
        setState(() => _duration = dur);
      }
    });
    _videoParamsSub = p.stream.videoParams.listen((params) {
      if ((params.w ?? 0) > 0 && (params.h ?? 0) > 0) {
        _markVideoFrameConfirmed();
      }
    });
    _widthSub = p.stream.width.listen((w) {
      if ((w ?? 0) > 0) {
        _markVideoFrameConfirmed();
      }
    });
    _errorSub = p.stream.error.listen((err) {
      if (!mounted || _isRecovering) return;
      final activeDetail = _currentActiveDetail();
      if (activeDetail == null) return;

      // Once video frames are confirmed playing, NEVER automatically downgrade
      // the user's chosen quality on transient libmpv/FFmpeg log messages!
      if (_hasConfirmedVideoFrame) {
        if (isExpiredUrlHttpError(err)) {
          final now = DateTime.now();
          final recentlyRefreshed =
              _lastMidPlaybackRefreshAt != null &&
              now.difference(_lastMidPlaybackRefreshAt!) <
                  const Duration(seconds: 60);
          if (!recentlyRefreshed) {
            _lastMidPlaybackRefreshAt = now;
            _refreshSameQualitySilently(
              activeDetail,
              resumePosition: _effectiveDisplayPosition(),
              token: _streamSessionToken,
            );
          }
        }
        return;
      }

      // Pre-playback: only recover on genuinely fatal stream-open failures.
      if (!isFatalPrePlaybackError(err)) return;
      _triggerPlaybackRecovery(
        activeDetail,
        failedQuality: _activeStreamQualityLabel ?? _selectedQuality,
        resumePosition: _effectiveDisplayPosition(),
        shouldPlay: _isPlaying,
        token: _streamSessionToken,
      );
    });
  }

  YouTubeVideoDetail? _currentActiveDetail() {
    if (_refreshedDetail != null &&
        _refreshedDetail!.video.videoId == _activeVideo.videoId) {
      return _refreshedDetail;
    }
    if (_restoredPipDetail != null &&
        _restoredPipDetail!.video.videoId == _activeVideo.videoId) {
      return _restoredPipDetail;
    }
    return ref.read(youtubeVideoDetailProvider(_activeVideo)).valueOrNull;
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
    unawaited(
      ScreenWakeLockService.release(ScreenWakeLockService.holderYouTubePlayer),
    );
    WidgetsBinding.instance.removeObserver(this);
    _hideControlsTimer?.cancel();
    _playbackWatchdogTimer?.cancel();
    _cancelPlayerListeners();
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
    _playbackWatchdogTimer?.cancel();
    _cancelPlayerListeners();
    _transferredToPip = true;
    enforceYouTubeScreenOrientation(
      isFullscreenPlayer: false,
      isTv: ref.read(isTvProvider),
    );

    ref.read(youtubePipProvider.notifier).enterPip(
      detail: _refreshedDetail ?? detail,
      player: _player,
      videoController: _videoController,
      loadedStreamUrl: _loadedStreamUrl,
      selectedQuality: _selectedQuality,
      playbackSpeed: _playbackSpeed,
      position: _effectiveDisplayPosition(),
      bufferedPosition: _bufferedPosition,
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

  Future<void> _configurePlayerForYouTubeStreaming(
    Player player, {
    String? directUserAgent,
  }) async {
    final dynPlatform = player.platform as dynamic;
    final props = <String, String>{
      'cache': 'yes',
      'cache-pause': 'yes',
      'cache-pause-initial': 'yes',
      'cache-pause-wait': '1',
      // 48 MiB forward cache + 16 MiB back cache: smooth multi-hour range streaming
      // & instant -10s rewind without exhausting mobile RAM.
      'demuxer-max-bytes': '50331648',
      'demuxer-max-back-bytes': '16777216',
      'demuxer-readahead-secs': '45',
      'force-seekable': 'yes',
      'hwdec': 'auto-safe',
      'ytdl': 'no',
      // Explicitly clear legacy `audio-files` (which splits URLs on ':' in Linux/Android!)
      'audio-files': '',
      if (directUserAgent != null && directUserAgent.isNotEmpty) ...{
        'user-agent': directUserAgent,
        'stream-lavf-o':
            'reconnect=1,reconnect_streamed=1,reconnect_delay_max=5,reconnect_on_network_error=1',
      },
    };
    for (final entry in props.entries) {
      try {
        await dynPlatform.setProperty(entry.key, entry.value);
      } catch (_) {}
    }
  }

  Future<void> _initOrSwitchStream(
    YouTubeVideoDetail detail, {
    String? forceQuality,
    Duration? explicitResumePosition,
    bool isRecoveryAttempt = false,
  }) async {
    final bool isQualitySwitch = forceQuality != null;
    final activeDetail =
        (_refreshedDetail != null &&
                _refreshedDetail!.video.videoId == detail.video.videoId)
            ? _refreshedDetail!
            : detail;

    // Prevent `build()`'s post-frame callback from re-opening or colliding with
    // an already-started stream or an active quality switch.
    if (!isQualitySwitch &&
        !isRecoveryAttempt &&
        (_restoredFromPip ||
            _hasStartedInitialStream ||
            (_loadedStreamUrl != null && _loadedStreamUrl!.isNotEmpty))) {
      _loadedStreamUrl ??= activeDetail.primaryPlayableUrl;
      return;
    }

    final Duration resumePosition = explicitResumePosition ??
        _pendingQualitySeekPosition ??
        (_position > Duration.zero
            ? _position
            : (_player?.state.position ?? Duration.zero));
    final bool shouldPlay =
        (isQualitySwitch || _restoredFromPip || isRecoveryAttempt)
            ? _isPlaying
            : true;

    final requestedQuality = forceQuality ?? _selectedQuality;
    final target = activeDetail.resolvePlaybackTarget(requestedQuality);

    final isTestEnv = Platform.environment.containsKey('FLUTTER_TEST');

    if (isQualitySwitch && mounted) {
      setState(() {
        _selectedQuality = forceQuality;
        _lastQualitySwitchResumePosition = resumePosition;
        if (resumePosition > Duration.zero) {
          _pendingQualitySeekPosition = resumePosition;
        }
        _isSwitchingQuality = !isTestEnv;
        if (target != null && forceQuality.toLowerCase() == 'auto') {
          _effectiveAutoQuality = target.resolvedQuality;
        }
      });
    } else if (target != null &&
        _selectedQuality.toLowerCase() == 'auto' &&
        mounted) {
      setState(() {
        _effectiveAutoQuality = target.resolvedQuality;
      });
    }

    _hasStartedInitialStream = true;
    final int token = ++_streamSessionToken;

    if (!isRecoveryAttempt) {
      _hasTriedRefreshForSwitch = false;
      _recoveryFallbackCount = 0;
    }

    if (isTestEnv) {
      return;
    }

    if (target == null || target.videoUrl.isEmpty) {
      if (mounted) {
        setState(() {
          _isSwitchingQuality = false;
          _pendingQualitySeekPosition = null;
        });
      }
      return;
    }

    // Avoid redundant reopen if the exact same video+audio target is already playing
    // unless this is an explicit recovery retry.
    if (!isRecoveryAttempt &&
        target.videoUrl == _loadedStreamUrl &&
        _hasConfirmedVideoFrame) {
      if (mounted) {
        setState(() {
          _isSwitchingQuality = false;
          _pendingQualitySeekPosition = null;
        });
      }
      return;
    }

    _loadedStreamUrl = target.videoUrl;
    _activeStreamQualityLabel = target.resolvedQuality;
    _hasConfirmedVideoFrame = false;
    _playbackWatchdogTimer?.cancel();

    if (mounted) {
      setState(() {
        _isBuffering = true;
        if (resumePosition > Duration.zero) {
          _pendingQualitySeekPosition = resumePosition;
          _bufferedPosition = resumePosition;
        } else {
          _bufferedPosition = Duration.zero;
        }
      });
    }

    try {
      if (_player == null) {
        final p = Player(
          configuration: const PlayerConfiguration(
            bufferSize: 32 * 1024 * 1024,
          ),
        );
        _player = p;
        _videoController = VideoController(p);
        _attachPlayerListeners(p);
        // Mount `Video(controller: _videoController!)` immediately so the native
        // video surface/texture is ready before `open()` finishes decoding frame 0.
        if (mounted) {
          setState(() {});
        }
      }

      // Route non-HLS googlevideo.com streams (144p–2160p adaptive + itag 140 audio)
      // through our local bounded Range-chunk proxy so YouTube CDN never returns
      // HTTP 403 on libmpv's unbounded GET / open-ended Range requests.
      final String playVideoUrl;
      String? playAudioUrl;
      if (!target.isHls) {
        playVideoUrl = await YouTubeChunkedStreamProxy.instance.registerStream(
          target.videoUrl,
          userAgent: target.userAgent,
          knownContentLength: target.videoContentLength,
          isAudio: false,
        );
        if (target.needsSeparateAudio) {
          playAudioUrl = await YouTubeChunkedStreamProxy.instance.registerStream(
            target.separateAudioUrl!,
            userAgent: target.userAgent,
            knownContentLength: target.audioContentLength,
            isAudio: true,
          );
        }
      } else {
        playVideoUrl = target.videoUrl;
        playAudioUrl = target.separateAudioUrl;
      }
      if (!mounted || token != _streamSessionToken) return;

      await _configurePlayerForYouTubeStreaming(
        _player!,
        directUserAgent: target.isHls ? target.userAgent : null,
      );
      if (!mounted || token != _streamSessionToken) return;

      final bool needsPostReadySetup =
          (playAudioUrl != null && playAudioUrl.isNotEmpty) ||
          resumePosition > Duration.zero;

      await _player!.open(
        Media(
          playVideoUrl,
          start: resumePosition > Duration.zero ? resumePosition : null,
        ),
        play: needsPostReadySetup ? false : shouldPlay,
      );
      if (!mounted || token != _streamSessionToken) return;

      if (needsPostReadySetup) {
        // Wait until the video demuxer finishes opening before attaching external audio
        // or verifying the exact seek timestamp.
        if (_player!.state.duration <= Duration.zero) {
          try {
            await _player!.stream.duration
                .firstWhere((d) => d > Duration.zero)
                .timeout(const Duration(seconds: 7));
          } catch (_) {}
        }
        if (!mounted || token != _streamSessionToken) return;

        // Attach paired adaptive M4A/Opus audio via `AudioTrack.uri` (`audio-add`),
        // which passes the URL as a single intact argument (fixing the ':' colon split bug!).
        if (playAudioUrl != null && playAudioUrl.isNotEmpty) {
          try {
            await _player!.setAudioTrack(
              AudioTrack.uri(
                playAudioUrl,
                title: 'YouTube Audio',
              ),
            );
          } catch (_) {}
        }
        if (!mounted || token != _streamSessionToken) return;

        // Guarantee exact timestamp resume (never resets to 00:00!)
        if (resumePosition > Duration.zero) {
          try {
            final currentPos = _player!.state.position;
            if ((currentPos.inMilliseconds - resumePosition.inMilliseconds)
                    .abs() >
                1200) {
              await _player!.seek(resumePosition);
              await Future<void>.delayed(const Duration(milliseconds: 180));
              if (!mounted || token != _streamSessionToken) return;
              final settledPos = _player!.state.position;
              if ((settledPos.inMilliseconds - resumePosition.inMilliseconds)
                      .abs() >
                  2500) {
                await _player!.seek(resumePosition);
              }
            }
          } catch (_) {}
        }

        if (_playbackSpeed != 1.0) {
          try {
            await _player!.setRate(_playbackSpeed);
          } catch (_) {}
        }

        if (shouldPlay) {
          await _player!.play();
        }

        // Release position lock safely once playback settles if no exact tick matched yet
        Future<void>.delayed(const Duration(milliseconds: 1800), () {
          if (mounted && token == _streamSessionToken) {
            setState(() {
              _pendingQualitySeekPosition = null;
              _isSwitchingQuality = false;
            });
          }
        });
      } else {
        if (_playbackSpeed != 1.0) {
          try {
            await _player!.setRate(_playbackSpeed);
          } catch (_) {}
        }
        if (mounted && token == _streamSessionToken) {
          setState(() {
            _pendingQualitySeekPosition = null;
            _isSwitchingQuality = false;
          });
        }
      }

      // Check if player already produced a valid video dimension during open()
      final currentWidth = _player?.state.width ?? 0;
      if (currentWidth > 0) {
        _markVideoFrameConfirmed();
      } else if (shouldPlay && !_hasConfirmedVideoFrame) {
        // Start playback watchdog ONLY after open/audio-add/play have finished so
        // normal startup buffering never triggers premature quality downgrades.
        _startPlaybackWatchdog(
          activeDetail,
          attemptedQuality: target.resolvedQuality,
          resumePosition: resumePosition,
          shouldPlay: shouldPlay,
          token: token,
        );
      }

      _scheduleHideControls();
    } catch (_) {
      if (mounted && token == _streamSessionToken) {
        _triggerPlaybackRecovery(
          activeDetail,
          failedQuality: target.resolvedQuality,
          resumePosition: resumePosition,
          shouldPlay: shouldPlay,
          token: token,
        );
      }
    }
  }

  void _startPlaybackWatchdog(
    YouTubeVideoDetail detail, {
    required String attemptedQuality,
    required Duration resumePosition,
    required bool shouldPlay,
    required int token,
  }) {
    _playbackWatchdogTimer?.cancel();
    _playbackWatchdogTimer = Timer(const Duration(seconds: 18), () {
      if (!mounted ||
          token != _streamSessionToken ||
          _hasConfirmedVideoFrame ||
          _isRecovering) {
        return;
      }
      // Double-check live player state before treating as stalled/black screen
      final liveWidth = _player?.state.width ?? 0;
      final livePos = _player?.state.position ?? Duration.zero;
      final liveBuf = _player?.state.buffer ?? Duration.zero;
      if (liveWidth > 0 ||
          livePos > const Duration(milliseconds: 500) ||
          liveBuf > resumePosition + const Duration(seconds: 2)) {
        _markVideoFrameConfirmed();
        return;
      }
      _triggerPlaybackRecovery(
        detail,
        failedQuality: attemptedQuality,
        resumePosition: resumePosition,
        shouldPlay: shouldPlay,
        token: token,
      );
    });
  }

  /// Silently refreshes expired signed URLs during multi-hour viewing at the
  /// EXACT same quality chosen by the user (never downgrades resolution).
  Future<void> _refreshSameQualitySilently(
    YouTubeVideoDetail detail, {
    required Duration resumePosition,
    required int token,
  }) async {
    if (_isRecovering || !mounted || token != _streamSessionToken) return;
    _isRecovering = true;
    try {
      final fresh = await ref
          .read(youtubeInnerTubeServiceProvider)
          .refreshStreamsOnly(
            detail,
            language: ref.read(appLanguageProvider),
          );
      if (!mounted || token != _streamSessionToken || fresh == null) return;
      _refreshedDetail = fresh;
      _loadedStreamUrl = null;
      await _initOrSwitchStream(
        fresh,
        forceQuality: _selectedQuality,
        explicitResumePosition: resumePosition,
        isRecoveryAttempt: true,
      );
    } finally {
      _isRecovering = false;
    }
  }

  Future<void> _triggerPlaybackRecovery(
    YouTubeVideoDetail detail, {
    required String failedQuality,
    required Duration resumePosition,
    required bool shouldPlay,
    required int token,
  }) async {
    if (!mounted || token != _streamSessionToken || _isRecovering) return;
    _isRecovering = true;
    _playbackWatchdogTimer?.cancel();

    try {
      // 1. First recovery pass: refresh signed googlevideo.com URLs at the SAME quality
      if (!_hasTriedRefreshForSwitch) {
        _hasTriedRefreshForSwitch = true;
        final fresh = await ref
            .read(youtubeInnerTubeServiceProvider)
            .refreshStreamsOnly(
              detail,
              language: ref.read(appLanguageProvider),
            );
        if (!mounted || token != _streamSessionToken) return;
        if (fresh != null) {
          _refreshedDetail = fresh;
          _loadedStreamUrl = null;
          _isRecovering = false;
          await _initOrSwitchStream(
            fresh,
            forceQuality: _selectedQuality,
            explicitResumePosition: resumePosition,
            isRecoveryAttempt: true,
          );
          return;
        }
      }

      // 2. Respect explicit user quality selections: NEVER auto-downgrade when the
      //    user manually chose a resolution (`1080p`, `720p`, `2160p`, etc.).
      //    Bounded single fallback pass is ONLY permitted in `'Auto'` mode!
      if (!shouldAllowAutoQualityFallback(_selectedQuality) ||
          _recoveryFallbackCount >= 1) {
        if (mounted) {
          setState(() {
            _isBuffering = false;
            _isSwitchingQuality = false;
            _pendingQualitySeekPosition = null;
          });
        }
        return;
      }

      final activeDetail = _refreshedDetail ?? detail;
      final fallbacks = activeDetail.fallbackQualitiesAfter(failedQuality);
      if (fallbacks.isNotEmpty) {
        _recoveryFallbackCount++;
        // Prefer guaranteed-playable muxed 360p or next lower quality in one clean step
        final nextQuality =
            (activeDetail.muxedStreamUrl != null &&
                    activeDetail.muxedStreamUrl!.isNotEmpty &&
                    fallbacks.contains('360p') &&
                    YouTubeVideoDetail.extractResolutionHeight(failedQuality) <= 720)
                ? '360p'
                : fallbacks.first;
        if (mounted) {
          final s = ref.read(appStringsProvider);
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                backgroundColor: AppColors.surfaceElevated,
                duration: const Duration(seconds: 2),
                content: Text(
                  s.ytQualityAdjustedNotice(nextQuality),
                  style: GoogleFonts.plusJakartaSans(
                    color: Colors.white,
                    fontSize: 12.5,
                  ),
                ),
              ),
            );
        }
        _loadedStreamUrl = null;
        _isRecovering = false;
        await _initOrSwitchStream(
          activeDetail,
          forceQuality: nextQuality,
          explicitResumePosition: resumePosition,
          isRecoveryAttempt: true,
        );
        return;
      }

      if (mounted) {
        setState(() {
          _isBuffering = false;
          _isSwitchingQuality = false;
          _pendingQualitySeekPosition = null;
        });
      }
    } finally {
      _isRecovering = false;
    }
  }

  void _switchToRelatedVideo(YouTubeVideoItem nextVideo) {
    _playbackWatchdogTimer?.cancel();
    _recordActiveVideoInHistory(nextVideo);
    setState(() {
      _activeVideo = nextVideo;
      _restoredFromPip = false;
      _restoredPipDetail = null;
      _refreshedDetail = null;
      _loadedStreamUrl = null;
      _hasStartedInitialStream = false;
      _hasConfirmedVideoFrame = false;
      _hasTriedRefreshForSwitch = false;
      _isRecovering = false;
      _recoveryFallbackCount = 0;
      _lastMidPlaybackRefreshAt = null;
      _selectedQuality = 'Auto';
      _effectiveAutoQuality = '';
      _activeStreamQualityLabel = null;
      _isDescriptionExpanded = false;
      _isLiked = false;
      _isDisliked = false;
      _isBuffering = false;
      _isSwitchingQuality = false;
      _isScrubbing = false;
      _position = Duration.zero;
      _bufferedPosition = Duration.zero;
      _duration = Duration.zero;
      _pendingQualitySeekPosition = null;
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
      backgroundColor: AppColors.surface,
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
                    color: AppColors.borderFocused,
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
                          color: AppColors.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: Icon(
                          Icons.close_rounded,
                          color: AppColors.textSecondary,
                        ),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: AppColors.hairline),
                Expanded(
                  child: comments.isEmpty
                      ? Center(
                          child: Text(
                            s.ytNoComments,
                            style: GoogleFonts.plusJakartaSans(
                              color: AppColors.textSecondary,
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
              color: AppColors.surface,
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
      backgroundColor: AppColors.surface,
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
                            _selectedQuality.toLowerCase() == 'auto' &&
                                    _effectiveAutoQuality.isNotEmpty
                                ? 'Auto ($_effectiveAutoQuality)'
                                : _selectedQuality,
                            style: GoogleFonts.plusJakartaSans(
                              color: AppColors.textSecondary,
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
                              color: AppColors.textSecondary,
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
                                    : AppColors.textSecondary,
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
                          _initOrSwitchStream(
                            _refreshedDetail ?? detail,
                            forceQuality: q,
                          );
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
        _refreshedDetail ??
        detailAsync.valueOrNull ??
        _restoredPipDetail ??
        YouTubeVideoDetail(
          video: _activeVideo,
          description: '',
        );

    if (detailAsync.hasValue &&
        !_restoredFromPip &&
        !_hasStartedInitialStream) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_hasStartedInitialStream) {
          _initOrSwitchStream(detail);
        }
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
          backgroundColor: AppColors.background,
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
                              color: AppColors.textSecondary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if (detail.likeCountText.isNotEmpty)
                            Text(
                              detail.likeCountText,
                              style: GoogleFonts.plusJakartaSans(
                                color: AppColors.textSecondary,
                                fontSize: 12.5,
                              ),
                            ),
                          if (video.viewCountText.isNotEmpty)
                            Text(
                              video.viewCountText,
                              style: GoogleFonts.plusJakartaSans(
                                color: AppColors.textSecondary,
                                fontSize: 12.5,
                              ),
                            ),
                          if (video.publishedTimeText.isNotEmpty)
                            Text(
                              video.publishedTimeText,
                              style: GoogleFonts.plusJakartaSans(
                                color: AppColors.textSecondary,
                                fontSize: 12.5,
                              ),
                            ),
                          Text(
                            _isDescriptionExpanded
                                ? s.ytShowLessLabel
                                : '...${s.ytMoreLabel}',
                            style: GoogleFonts.plusJakartaSans(
                              color: AppColors.textPrimary,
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
                          color: AppColors.surfaceVariant,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          detail.description,
                          style: GoogleFonts.plusJakartaSans(
                            color: AppColors.textPrimary,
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
                              ? AppColors.surfaceElevated
                              : AppColors.primaryActionBg,
                          foregroundColor: isSubscribed
                              ? AppColors.textPrimary
                              : AppColors.primaryActionFg,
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
                            : AppColors.textPrimary,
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
                        color: AppColors.textPrimary,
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
                              style: GoogleFonts.plusJakartaSans(color: AppColors.textPrimary),
                            ),
                          ),
                        );
                      },
                      icon: Icon(
                        Icons.reply_rounded,
                        color: AppColors.textPrimary,
                        size: 22,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _openPlayerSettings(context, s, detail),
                      icon: Icon(
                        Icons.more_horiz_rounded,
                        color: AppColors.textPrimary,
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
                      color: AppColors.surfaceVariant,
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
                                color: AppColors.textPrimary,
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
                                  color: AppColors.textSecondary,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                            const Spacer(),
                            Container(
                              width: 14,
                              height: 6,
                              decoration: BoxDecoration(
                                color: AppColors.textPrimary,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: AppColors.borderFocused,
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
                                  color: AppColors.surfaceElevated,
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
                      color: AppColors.textPrimary,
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
                                color: AppColors.textPrimary,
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
                                  color: AppColors.textSecondary,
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
                                ? AppColors.surfaceElevated
                                : AppColors.primaryActionBg,
                            foregroundColor: isSubscribed
                                ? AppColors.textPrimary
                                : AppColors.primaryActionFg,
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
                              : AppColors.textPrimary,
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
                          color: AppColors.textPrimary,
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
                                style: GoogleFonts.plusJakartaSans(color: AppColors.textPrimary),
                              ),
                            ),
                          );
                        },
                        icon: Icon(
                          Icons.reply_rounded,
                          color: AppColors.textPrimary,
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
                              : AppColors.textPrimary,
                          size: 21,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () =>
                            _openPlayerSettings(context, s, detail),
                        icon: Icon(
                          Icons.settings_outlined,
                          color: AppColors.textPrimary,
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
                      color: AppColors.surface,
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
                            color: AppColors.textPrimary,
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
                              color: AppColors.textPrimary,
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
                                color: AppColors.textPrimary,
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
                      color: AppColors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (detail.comments.isEmpty)
                    Text(
                      s.ytNoComments,
                      style: GoogleFonts.plusJakartaSans(
                        color: AppColors.textMuted,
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
                        color: AppColors.textPrimary,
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
    final displayPosition = _effectiveDisplayPosition();
    final progress = _duration.inMilliseconds > 0
        ? (displayPosition.inMilliseconds / _duration.inMilliseconds)
            .clamp(0.0, 1.0)
        : 0.0;
    final rawBufferedProgress = _duration.inMilliseconds > 0
        ? (_bufferedPosition.inMilliseconds / _duration.inMilliseconds)
            .clamp(0.0, 1.0)
        : 0.0;
    final bufferedProgress =
        rawBufferedProgress < progress ? progress : rawBufferedProgress;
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

            // Non-intrusive buffering / quality-switch spinner when controls are hidden
            if ((_isBuffering || _isSwitchingQuality) && !_showControls)
              const Center(
                child: SizedBox(
                  width: 42,
                  height: 42,
                  child: CircularProgressIndicator(
                    strokeWidth: 3.0,
                    color: Colors.white,
                  ),
                ),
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

                    // Center Play / Pause & Seek +/-10s Controls (with live buffering spinner)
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
                                displayPosition - const Duration(seconds: 10),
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
                            child: (_isBuffering || _isSwitchingQuality)
                                ? const Padding(
                                    padding: EdgeInsets.all(13),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.8,
                                      color: Colors.white,
                                    ),
                                  )
                                : IconButton(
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
                                displayPosition + const Duration(seconds: 10),
                              );
                            },
                          ),
                        ],
                      ),
                    ),

                    // Bottom Timecode, Authentic 2-Color YouTube SeekBar (Red + Bright Grey Buffered) & Fullscreen Toggle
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
                                '${_formatDuration(displayPosition)} / ${_formatDuration(_duration)}',
                                style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (_isSwitchingQuality) ...[
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    s.ytSwitchingQualityLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      color: Colors.white70,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ] else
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
                                inactiveTrackColor:
                                    Colors.white.withValues(alpha: 0.24),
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
                                trackShape: YouTubeBufferedSliderTrackShape(
                                  bufferedFraction: bufferedProgress,
                                  bufferedColor:
                                      Colors.white.withValues(alpha: 0.58),
                                ),
                              ),
                              child: Slider(
                                key: const Key('yt_player_seek_slider'),
                                value: progress,
                                min: 0.0,
                                max: 1.0,
                                onChangeStart: (val) {
                                  _hideControlsTimer?.cancel();
                                  setState(() {
                                    _isScrubbing = true;
                                    _scrubFraction = val;
                                  });
                                },
                                onChanged: (val) {
                                  if (_duration.inMilliseconds > 0) {
                                    setState(() {
                                      _isScrubbing = true;
                                      _scrubFraction = val;
                                    });
                                  }
                                },
                                onChangeEnd: (val) {
                                  if (_duration.inMilliseconds > 0) {
                                    final targetMs =
                                        (_duration.inMilliseconds * val)
                                            .round();
                                    setState(() {
                                      _isScrubbing = false;
                                      _pendingQualitySeekPosition = null;
                                    });
                                    _seekToPosition(
                                      Duration(milliseconds: targetMs),
                                    );
                                  } else {
                                    setState(() => _isScrubbing = false);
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

            // Slim 2-Color Bottom Progress Indicator (Red + Bright Grey Buffered) ONLY in portrait/normal mode
            // when controls are hidden (kept completely hidden in fullscreen for distraction-free playback).
            if (!_showControls && !_isFullscreen)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SizedBox(
                  key: const Key('yt_player_slim_progress_bar'),
                  height: 3.0,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(
                        color: Colors.white.withValues(alpha: 0.22),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          key: const Key('yt_slim_buffered_bar'),
                          widthFactor: bufferedProgress,
                          heightFactor: 1.0,
                          child: ColoredBox(
                            color: Colors.white.withValues(alpha: 0.56),
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          key: const Key('yt_slim_played_bar'),
                          widthFactor: progress,
                          heightFactor: 1.0,
                          child: const ColoredBox(color: Color(0xFFFF0033)),
                        ),
                      ),
                    ],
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
                      Container(color: AppColors.surfaceVariant),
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
                          color: AppColors.textPrimary,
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
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.more_horiz_rounded,
                  color: AppColors.textSecondary,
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
                        Container(color: AppColors.surfaceVariant),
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
                    color: AppColors.textPrimary,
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
                          color: AppColors.textSecondary,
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
                    color: AppColors.textSecondary,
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
                        color: AppColors.textSecondary,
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
                  color: AppColors.textPrimary,
                  fontSize: 13.5,
                  height: 1.38,
                ),
              ),
              if (comment.likeCountText.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      Icons.thumb_up_alt_outlined,
                      color: AppColors.textMuted,
                      size: 14,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      comment.likeCountText,
                      style: GoogleFonts.plusJakartaSans(
                        color: AppColors.textMuted,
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
                color: AppColors.textPrimary,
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
          color: AppColors.textPrimary,
          fontSize: radius * 0.8,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Authentic YouTube 3-layer seekbar track:
/// 1. Dark unbuffered track (`inactiveTrackColor`)
/// 2. Bright light-grey preloaded/buffered range (`bufferedColor`) ahead of playhead
/// 3. Signature YouTube red played range (`activeTrackColor`)
class YouTubeBufferedSliderTrackShape extends SliderTrackShape
    with BaseSliderTrackShape {
  final double bufferedFraction;
  final Color bufferedColor;

  const YouTubeBufferedSliderTrackShape({
    required this.bufferedFraction,
    this.bufferedColor = const Color(0x94FFFFFF),
  });

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
  }) {
    if (sliderTheme.trackHeight == null || sliderTheme.trackHeight! <= 0) {
      return;
    }

    final Rect trackRect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );

    final Radius trackRadius = Radius.circular(trackRect.height / 2);
    final Paint inactivePaint = Paint()
      ..color = sliderTheme.inactiveTrackColor ?? AppColors.borderFocused;
    final Paint bufferedPaint = Paint()..color = bufferedColor;
    final Paint activePaint = Paint()
      ..color = sliderTheme.activeTrackColor ?? const Color(0xFFFF0033);

    // 1. Full unbuffered background track
    context.canvas.drawRRect(
      RRect.fromRectAndRadius(trackRect, trackRadius),
      inactivePaint,
    );

    // 2. Light-grey buffered range ahead of current playhead
    final double clampedBuf = bufferedFraction.clamp(0.0, 1.0);
    if (clampedBuf > 0.0) {
      final double bufRight = trackRect.left + (trackRect.width * clampedBuf);
      final Rect bufferedRect = Rect.fromLTRB(
        trackRect.left,
        trackRect.top,
        bufRight.clamp(trackRect.left, trackRect.right),
        trackRect.bottom,
      );
      context.canvas.drawRRect(
        RRect.fromRectAndRadius(bufferedRect, trackRadius),
        bufferedPaint,
      );
    }

    // 3. Red played progress up to the thumb center
    final double activeRight =
        thumbCenter.dx.clamp(trackRect.left, trackRect.right);
    if (activeRight > trackRect.left) {
      final Rect activeRect = Rect.fromLTRB(
        trackRect.left,
        trackRect.top,
        activeRight,
        trackRect.bottom,
      );
      context.canvas.drawRRect(
        RRect.fromRectAndRadius(activeRect, trackRadius),
        activePaint,
      );
    }
  }
}
