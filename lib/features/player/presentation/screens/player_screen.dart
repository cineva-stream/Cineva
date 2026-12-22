import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:window_manager/window_manager.dart';
import 'package:file_picker/file_picker.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/platform/edge_to_edge.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/platform/screen_wakelock_service.dart';
import '../../data/models/subtitle_cue.dart';
import '../../data/services/subtitle_service.dart';
import '../../data/services/subtitle_translator_service.dart';
import '../../data/services/vixsrc_stream_service.dart';
import '../../data/services/smart_stream_service.dart';
import '../../data/services/offline_next_episode_resolver.dart';
import '../../data/services/player_av_sync_config.dart';
import '../../data/services/provider_loader_service.dart';
import '../../data/models/audio_dubbing_models.dart';
import '../../data/models/provider_stream_models.dart';
import '../../domain/models/next_episode_candidate.dart';
import '../../../rating/data/services/rating_prompt_service.dart';
import '../../../rating/domain/models/rating_prompt_config.dart';
import '../../../rating/presentation/widgets/app_rating_modal.dart';
import '../../../remote_config/data/services/provider_control_service.dart';
import '../../../settings/data/settings_service.dart';
import '../../../settings/data/subtitle_languages.dart';
import '../../../sync/data/services/device_handoff_service.dart';
import '../../../watch_party/domain/models/watch_party_room.dart';
import '../../../watch_party/presentation/providers/watch_party_provider.dart';
import '../../../watch_party/presentation/widgets/watch_party_chat_panel.dart';
import '../../../watch_party/presentation/widgets/watch_party_side_view.dart';
import '../../../watch_party/presentation/widgets/watch_party_floating_reactions.dart';
import '../../../watch_party/presentation/widgets/watch_party_dynamic_island.dart';
import '../../../history/data/models/watch_history_item.dart';
import '../../../history/data/repositories/watch_history_repository.dart';
import '../../../download/data/services/local_stream_server.dart';
import '../../../download/data/services/offline_mp4_builder.dart';
import '../../../download/data/services/video_download_service.dart';
import '../../../download/presentation/providers/download_provider.dart';
import '../providers/mini_player_provider.dart';
import '../providers/player_providers.dart';
import '../../data/services/next_episode_timing_service.dart';
import '../../data/services/skip_intro_timing_service.dart';
import '../../domain/models/next_episode_timing.dart';
import '../../domain/models/skip_intro_timing.dart';
import '../widgets/auto_next_episode_card.dart';
import '../widgets/custom_subtitle_overlay.dart';
import '../widgets/next_episode_timing_panel.dart';
import '../widgets/skip_intro_floating_pill.dart';
import '../widgets/skip_intro_timing_panel.dart';
import '../widgets/player_double_tap_feedback_overlay.dart';
import '../widgets/player_gesture_tutorial_overlay.dart';
import '../widgets/scene_bookmark_quote_sheet.dart';
import '../widgets/timeline_mini_preview_bubble.dart';
import '../../data/services/scene_bookmark_service.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../../core/platform/device_form_factor.dart';
import '../../../../shared/widgets/tv_focusable.dart';

enum _PlayerLoadingStep {
  searching,
  connecting,
  preparingBuffer,
  preparingBackup,
  preparingOffline,
  preparingMp4,
  preparingEpisode,
}

enum _PlayerMiniPopup {
  none,
  quality,
  subtitle,
  subtitleSettings,
  volume,
  server,
  sleepTimer,
}

enum _SidePanelPage {
  main,
  quality,
  audio,
  subtitleTrack,
  subtitleSettings,
  server,
  speed,
  info,
  watchParty,
  ratingPrompt,
  nextEpisodeTiming,
  skipIntroTiming,
}

/// Full-featured Cinema Player Screen with edge-to-edge notch rendering,
/// audio amplification (up to 150%), customizable subtitle background,
/// and transparent mini popups.
class PlayerScreen extends ConsumerStatefulWidget {
  final String magnetLink;
  final String title;
  final String? imdbId;
  final int? season;
  final int? episode;
  final int? tmdbId;
  final String? mediaType;
  final String? posterPath;
  final String? backdropPath;
  final String? episodeTitle;
  final int? initialPositionMs;
  final String? localVideoPath;
  final String? localSubtitlePath;
  final String? overview;

  const PlayerScreen({
    super.key,
    required this.magnetLink,
    required this.title,
    this.imdbId,
    this.season,
    this.episode,
    this.tmdbId,
    this.mediaType,
    this.posterPath,
    this.backdropPath,
    this.episodeTitle,
    this.initialPositionMs,
    this.localVideoPath,
    this.localSubtitlePath,
    this.overview,
  });

  /// Computes the smooth micro-speed catch-up playback rate for Watch Party
  /// when a participant drifts slightly from the target playback position.
  ///
  /// - [driftSeconds] = `targetSeconds - currentSeconds`
  /// - If `1.0 <= driftSeconds <= 3.5` (behind target): returns `1.05`
  /// - If `-3.0 <= driftSeconds <= -1.0` (ahead of target): returns `0.95`
  /// - Otherwise: returns `1.0`
  static double computeWatchPartyCatchUpRate(double driftSeconds) {
    if (driftSeconds >= 1.0 && driftSeconds <= 3.5) {
      return 1.05;
    }
    if (driftSeconds <= -1.0 && driftSeconds >= -3.0) {
      return 0.95;
    }
    return 1.0;
  }

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  // ── Native Video Player (media_kit / mpv) ──
  late final Player _player;
  late final VideoController _videoController;
  bool _useNativePlayer = true;
  StreamSubscription? _posSub;
  StreamSubscription? _durSub;
  StreamSubscription? _playingSub;
  StreamSubscription? _completedSub;
  StreamSubscription? _bufferingSub;
  StreamSubscription? _trackSub;
  StreamSubscription? _tracksSub;

  // ── Seekbar Scrubbing / Hover Video Frame Preview ──
  Player? _previewPlayer;
  VideoController? _previewVideoController;
  StreamSubscription<int?>? _previewWidthSub;
  bool _previewHasVideoFrame = false;
  Timer? _previewSeekDebounce;
  Duration? _lastPreviewSeekTarget;
  String? _lastPreviewMediaUri;

  // ── Fallback WebView Controller ──
  WebViewController? _webViewController;

  // ── Smart Stream Multi-Server & Direct Engine ──
  SmartStreamServer _currentServer = SmartStreamService.servers[0];
  List<SmartStreamServer> _availableServers = SmartStreamService.servers;
  bool _isManualServerSelection = false;
  Map<int, int> _tvSeasonEpisodeCounts = const {};
  bool _tvSeasonMetadataLoaded = false;
  NextEpisodeCandidate? _cachedOnlineNextEpisode;
  NextEpisodeTiming? _communityNextTiming;
  bool _communityTimingLoaded = false;
  bool _hasPromptedNextTimingInSession = false;
  SkipIntroTiming? _communitySkipIntro;
  bool _skipIntroLoaded = false;
  bool _skipIntroDismissedForCurrentItem = false;
  SkipIntroEvaluation _skipIntroEval = SkipIntroEvaluation.hidden;
  int? _currentTmdbId;
  String? _currentImdbId;
  bool _isWebPlaying = false;

  // ── Audio & Dubbing Discovery State ──
  String? _originalLanguage;
  VideoProvider? _activeVideoProvider;
  String? _activeStreamUrl;
  Map<String, String>? _activeStreamHeaders;
  List<RegularVideoLinks> _activeProviderLinks = const [];
  List<HlsAudioRendition> _activeHlsAudioRenditions = const [];
  List<DiscoveredAudioOption> _embeddedAudioOptions = const [];
  List<DiscoveredAudioOption> _alternateDubbingOptions = const [];
  String? _activeDubbingOptionId;
  bool _isScanningDubbing = false;
  bool _hasScannedDubbing = false;
  bool _isSwitchingAudioStream = false;
  int _dubbingScanGeneration = 0;

  // ── Playback State ──
  bool _isLoading = true;
  bool _isBuffering = false;
  _PlayerLoadingStep _loadingStep = _PlayerLoadingStep.searching;
  String? _customLoadingStatus;

  static String _formatResolutionLabel(String quality) {
    if (quality == 'Auto') {
      return 'Auto (1080p)';
    } else if (quality == '1080p') {
      return '1080p FHD';
    } else if (quality == '720p') {
      return '720p HD';
    } else if (quality == '480p' || quality == '360p') {
      return '$quality SD';
    } else {
      return '$quality HD';
    }
  }

  late String _currentQuality = SettingsService.getDefaultQuality();
  late String _resolutionLabel = _formatResolutionLabel(_currentQuality);
  bool _hasAppliedDefaultQuality = false;
  bool _isSwitchingQuality = false;
  Duration? _qualityRestorePos;
  bool _streamNotFound = false;

  String _getLoadingStatusText(AppStrings s) {
    if (_customLoadingStatus != null) return _customLoadingStatus!;
    switch (_loadingStep) {
      case _PlayerLoadingStep.searching:
        return s.playerSearchingStream;
      case _PlayerLoadingStep.connecting:
        return s.playerConnectingStream;
      case _PlayerLoadingStep.preparingBuffer:
        return s.playerPreparingFastBuffer;
      case _PlayerLoadingStep.preparingBackup:
        return s.playerPreparingBackup;
      case _PlayerLoadingStep.preparingOffline:
        return s.playerPreparingOffline;
      case _PlayerLoadingStep.preparingMp4:
        return s.playerPreparingMp4;
      case _PlayerLoadingStep.preparingEpisode:
        return s.playerPreparingEpisode(_currentEpisode ?? 1);
    }
  }

  /// Minimalist, badge-free, borderless loading overlay displaying the movie or
  /// TV episode backdrop thumbnail with a smooth dark cinema vignette.
  Widget _buildMinimalistLoadingOverlay(AppStrings s) {
    final rawPath = _currentBackdropPath ?? _currentPosterPath;
    final hasImage = rawPath != null && rawPath.trim().isNotEmpty;
    final imageUrl = hasImage
        ? (rawPath.startsWith('http')
              ? rawPath
              : ApiConstants.imageUrl(
                  rawPath,
                  size: ApiConstants.backdropLarge,
                ))
        : null;
    final isTvEpisode = _currentSeason != null && _currentEpisode != null;
    final statusText = _getLoadingStatusText(s);

    return Positioned.fill(
      child: ColoredBox(
        color: AppColors.background,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 1. Episode Still or Movie Backdrop Thumbnail
            if (imageUrl != null)
              CachedNetworkImage(
                imageUrl: imageUrl,
                fit: BoxFit.cover,
                fadeInDuration: const Duration(milliseconds: 280),
                placeholder: (_, _) => const ColoredBox(color: Colors.black),
                errorWidget: (_, _, _) => const ColoredBox(color: Colors.black),
              ),

            // 2. Smooth Dark Cinema Vignette (keeps thumbnail subtle & foreground legible)
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: hasImage ? 0.86 : 0.96),
                    Colors.black.withValues(alpha: hasImage ? 0.64 : 0.94),
                    Colors.black.withValues(alpha: hasImage ? 0.64 : 0.94),
                    Colors.black.withValues(alpha: hasImage ? 0.90 : 0.98),
                  ],
                  stops: const [0.0, 0.32, 0.68, 1.0],
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment.center,
                  radius: 0.95,
                  colors: [
                    Colors.black.withValues(alpha: 0.20),
                    Colors.black.withValues(alpha: 0.65),
                  ],
                ),
              ),
            ),

            // 3. Minimalist Foreground (No borders, no badges, no excess color)
            SafeArea(
              child: Stack(
                children: [
                  Positioned(
                    top: 8,
                    left: 12,
                    child: IconButton(
                      onPressed: _handleExit,
                      splashRadius: 22,
                      icon: Icon(
                        Icons.arrow_back_ios_new_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 36),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 34,
                            height: 34,
                            child: CircularProgressIndicator(
                              color: Colors.white.withValues(alpha: 0.88),
                              strokeWidth: 2.2,
                            ),
                          ),
                          const SizedBox(height: 22),
                          Text(
                            widget.title,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                              height: 1.22,
                            ),
                          ),
                          if (isTvEpisode) ...[
                            const SizedBox(height: 6),
                            Text(
                              _formattedEpisodeSubtitle,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                color: Colors.white.withValues(alpha: 0.72),
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            child: Text(
                              statusText,
                              key: ValueKey<String>(statusText),
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                color: AppColors.textSecondary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w400,
                                letterSpacing: 0.15,
                              ),
                            ),
                          ),
                        ],
                      ),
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

  String _getTargetTranslateLang() {
    final prefLang = SettingsService.getDefaultSubtitleLang();
    if (prefLang != 'off') {
      return prefLang.toLowerCase();
    }
    final appLang = ref.read(appLanguageProvider);
    return appLang == AppLanguage.en
        ? 'en'
        : (appLang == AppLanguage.hi ? 'hi' : 'id');
  }

  Duration _position = Duration.zero;
  final ValueNotifier<Duration> _positionNotifier = ValueNotifier<Duration>(
    Duration.zero,
  );
  Duration _duration = Duration.zero;
  bool _isPlaying = true;
  BoxFit _fitMode =
      BoxFit.cover; // Default cover to expand through camera cutout!

  // ── Audio Volume & Boost State ──
  double _volume = 100.0; // 0 to 150% (boosted)
  double _preMuteVolume = 100.0;
  bool _showVolumeIndicator = false;
  Timer? _volumeIndicatorTimer;

  // ── Hold-for-2x Speed State ──
  bool _isHolding2x = false;
  double _speedBeforeHold = 1.0;

  // ── Screen Lock State ──
  bool _isScreenLocked = false;
  bool _showLockedOverlay = false;
  Timer? _lockedOverlayTimer;

  // ── Sleep Timer State ──
  Timer? _sleepTimer;
  int? _sleepTimerMinutesSelected; // null = Off, -1 = End of Episode, >0 = minutes
  Duration? _sleepTimerRemaining;
  bool _sleepAtEndOfEpisode = false;
  bool _hasTriggeredEndOfEpisodeSleep = false;

  // ── Desktop Fullscreen & Native PiP / Mini-Player State ──
  bool _isDesktopFullScreen = false;
  static const MethodChannel _pipChannel = MethodChannel(
    'com.cinevagroup.cinevastream/pip',
  );
  bool _transferredToMiniPlayer = false;
  bool _isInNativePip = false;

  bool get _isDesktopPlatform =>
      !kIsWeb &&
      !Platform.environment.containsKey('FLUTTER_TEST') &&
      (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  // ── Screen Brightness State ──
  static const MethodChannel _brightnessChannel = MethodChannel(
    'com.cinevagroup.cinevastream/brightness',
  );
  double _brightness = 0.5; // 0.05 to 1.0 (5% to 100%)
  bool _showBrightnessIndicator = false;
  Timer? _brightnessIndicatorTimer;

  // ── Controls & Mini Popups State ──
  bool _showControls = false;
  Timer? _controlsTimer;
  Timer? _watchPartyHostSyncTimer;
  Timer? _watchPartyCatchUpTimer;
  bool _isWatchPartyCatchUpActive = false;
  _PlayerMiniPopup _activePopup = _PlayerMiniPopup.none;
  int _subtitleSettingsTab = 0; // 0: Waktu (Sync), 1: Tampilan
  bool _isShowingSubtitleSettingsInPopup = false;

  // ── 3-Zone Double-Tap Feedback HUD & Live Gesture Tutorial State ──
  double? _lastDoubleTapLocalX;
  PlayerDoubleTapZone? _activeDoubleTapZone;
  int _accumulatedSeekSeconds = 0;
  bool _lastDoubleTapPausedState = false;
  int _doubleTapFeedbackNonce = 0;
  Timer? _doubleTapFeedbackTimer;
  bool _showGestureTutorial = false;
  bool _wasPlayingBeforeTutorial = false;
  bool _hasTriggeredAutoTutorial = false;

  // ── Lazy Preview Media & HLS A/V Desync Self-Healing State ──
  Media? _pendingPreviewMedia;
  Timer? _videoTrackRecoveryDebounce;
  Timer? _avSyncMonitorTimer;
  DateTime? _lastAvDesyncResyncAt;
  bool _isResyncingAvDrift = false;

  // ── Desktop Mouse Cursor & Vibration Filter State ──
  static const double _mouseMoveThreshold = 14.0;
  Offset? _lastMousePosition;

  bool get _isCursorVisible {
    if (!kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
      return _showControls ||
          _isSidePanelOpen ||
          _isLoading ||
          _streamNotFound ||
          _showGestureTutorial ||
          _activePopup != _PlayerMiniPopup.none;
    }
    return true;
  }

  // ── Right Side Panel State (YouTube-style Collapsible Drawer) ──
  bool _isSidePanelOpen = false;
  _SidePanelPage _sidePanelPage = _SidePanelPage.main;
  double _playbackSpeed = 1.0;

  // ── Realtime Rating Prompt Side Panel Subscription ──
  StreamSubscription<RatingPromptConfig?>? _ratingPromptSub;
  RatingPromptConfig? _activeRatingPrompt;
  String? _lastShownRatingPromptId;

  // ── Subtitles State ──
  List<SubtitleInfo> _availableSubtitles = [];
  List<SubtitleInfo> _streamSubtitles = [];
  SubtitleInfo? _selectedSubtitle;
  bool _isAutoTranslating = false;
  double _translationProgress = 0.0;
  bool _isSubtitleTranslated = false;
  final Map<String, List<SubtitleCue>> _customSubtitleCues = {};

  DateTime _lastHistorySaveTime = DateTime.now();
  bool _hasRestoredPosition = false;
  bool _hasAutoPlayedNext = false;
  bool _nextEpisodeButtonVisible = false;
  int? _nextEpisodeCountdownSecs;
  bool _autoPlayCancelledForCurrentEpisode = false;
  bool _isSwitchingEpisode = false;

  // ── TV Series Episode & Media State (Allows seamless in-place episode skipping) ──
  late int? _currentSeason = widget.season;
  late int? _currentEpisode = widget.episode;
  late String? _currentEpisodeTitle =
      widget.episodeTitle ??
      (widget.episode != null ? 'Episode ${widget.episode}' : null);
  late String? _currentEpisodeName = _cleanEpisodeName(widget.episodeTitle);
  late String? _currentLocalVideoPath = widget.localVideoPath;
  late String? _currentLocalSubtitlePath = widget.localSubtitlePath;
  late int? _initialPositionMs = widget.initialPositionMs;
  late String? _currentOverview = widget.overview;
  late String? _currentBackdropPath = widget.backdropPath;
  late String? _currentPosterPath = widget.posterPath;

  // ── Seekbar Hover & Scrubbing Mini Preview ──
  bool _isHoveringSeekbar = false;
  double _hoverSeekbarX = 0.0;
  Duration _previewTargetDuration = Duration.zero;
  bool _isScrubbingTouch = false;

  String? get _resolvedPreviewBackdropUrl {
    final path = _currentBackdropPath ??
        _currentPosterPath ??
        widget.backdropPath ??
        widget.posterPath;
    if (path == null || path.trim().isEmpty) return null;
    if (path.startsWith('http')) return path;
    return ApiConstants.imageUrl(path, size: ApiConstants.backdropMedium);
  }

  static String _cleanEpisodeName(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    var cleaned = raw.trim();
    cleaned = cleaned.replaceFirst(
      RegExp(r'^S\d+\s*:\s*E\d+\s*[-:•]?\s*', caseSensitive: false),
      '',
    );
    cleaned = cleaned.replaceFirst(
      RegExp(
        r'^Season\s+\d+\s*(?:[-:•]\s*)?Episode\s+\d+\s*[-:•]?\s*',
        caseSensitive: false,
      ),
      '',
    );
    cleaned = cleaned.replaceFirst(
      RegExp(r'^Episode\s+\d+\s*[-:•]?\s*', caseSensitive: false),
      '',
    );
    if (cleaned.startsWith('(') && cleaned.endsWith(')')) {
      cleaned = cleaned.substring(1, cleaned.length - 1).trim();
    }
    if (RegExp(r'^\d+$').hasMatch(cleaned)) return '';
    return cleaned.trim();
  }

  String get _formattedEpisodeSubtitle {
    final base = 'Season $_currentSeason - Episode $_currentEpisode';
    final name = _currentEpisodeName?.trim();
    if (name != null && name.isNotEmpty) {
      return '$base ($name)';
    }
    return base;
  }

  @override
  void initState() {
    super.initState();
    unawaited(
      ScreenWakeLockService.acquire(ScreenWakeLockService.holderPlayer),
    );
    _fetchOverviewIfNeeded();
    _loadCommunityNextEpisodeTiming();
    _loadCommunitySkipIntroTiming();
    // Immersive landscape cinema mode covering status bar and notch area
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setSystemUIOverlayStyle(
      CinevaEdgeToEdge.overlayStyleFor(
        AppColors.isLight ? Brightness.light : Brightness.dark,
      ),
    );

    // Listen to Native Android Picture-in-Picture mode changes
    if (!kIsWeb &&
        !Platform.environment.containsKey('FLUTTER_TEST') &&
        Platform.isAndroid) {
      _pipChannel.setMethodCallHandler((call) async {
        if (call.method == 'onPipChanged' && mounted) {
          final inPip = call.arguments == true;
          setState(() {
            _isInNativePip = inPip;
            if (inPip) {
              _showControls = false;
              _isSidePanelOpen = false;
              _activePopup = _PlayerMiniPopup.none;
            }
          });
        }
      });
      _setNativeAutoPip(true);
    }

    // Register active player screen so global Rating bottom sheet yields to this side panel
    RatingPromptService.registerPlayerScreenActive();

    // Listen for live realtime "Rating App & Suggestion" prompt while watching
    // Opens smoothly in the right collapsible side panel (shrinking video gracefully
    // just like the Settings panel) so playback is never obstructed.
    if (!kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST')) {
      _ratingPromptSub = RatingPromptService.watchActivePrompt().listen(
        (prompt) {
          if (!mounted || prompt == null) return;
          if (_isInNativePip || _showGestureTutorial) return;
          if (_lastShownRatingPromptId == prompt.promptId ||
              RatingPromptService.wasPromptShownInSession(prompt.promptId)) {
            return;
          }

          _lastShownRatingPromptId = prompt.promptId;
          RatingPromptService.markPromptShownInSession(prompt.promptId);
          _activeRatingPrompt = prompt;
          _openSidePanel(_SidePanelPage.ratingPrompt);
        },
        onError: (_) {},
      );
    }

    // Check if we are expanding or resuming an active In-App Mini-Player session
    final existingMiniSession = ref.read(miniPlayerProvider);
    if (existingMiniSession != null &&
        (existingMiniSession.isExpandingToFullPlayer ||
            existingMiniSession.matchesMedia(
              tmdbId: widget.tmdbId,
              mediaType: widget.mediaType,
              season: _currentSeason,
              episode: _currentEpisode,
              title: widget.title,
            ))) {
      final reclaimed = ref.read(miniPlayerProvider.notifier).takeOverSession()!;
      _player = reclaimed.player;
      _videoController = reclaimed.videoController;
      _useNativePlayer = true;
      final reclaimedMedias = _player.state.playlist.medias;
      if (reclaimedMedias.isNotEmpty) {
        unawaited(_syncPreviewMedia(reclaimedMedias.first));
      }
      _position = reclaimed.position;
      _positionNotifier.value = reclaimed.position;
      _duration = reclaimed.duration;
      _isPlaying = reclaimed.isPlaying;
      _isBuffering = reclaimed.isBuffering;
      _volume = reclaimed.volume;
      _preMuteVolume = reclaimed.volume > 0 ? reclaimed.volume : 100.0;
      _playbackSpeed = reclaimed.playbackSpeed;
      _currentQuality = reclaimed.currentQuality;
      _resolutionLabel = reclaimed.resolutionLabel;
      _currentServer = reclaimed.currentServer;
      _availableServers = reclaimed.availableServers;
      _availableSubtitles = List<SubtitleInfo>.from(reclaimed.availableSubtitles);
      _streamSubtitles = List<SubtitleInfo>.from(reclaimed.streamSubtitles);
      _selectedSubtitle = reclaimed.selectedSubtitle;
      _isSubtitleTranslated = reclaimed.isSubtitleTranslated;
      _customSubtitleCues.addAll(reclaimed.customSubtitleCues);
      _isLoading = false;
      _streamNotFound = false;
      _hasRestoredPosition = true;
      _hasAppliedDefaultQuality = true;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(subtitleStyleProvider.notifier).reloadFromSettings();
          ref.read(activeSubtitleCuesProvider.notifier).state =
              reclaimed.activeCues;
        }
      });

      _listenToPlayerStreams();
      _resetControlsTimer();
      return;
    } else if (existingMiniSession != null) {
      // A different media was playing in Mini-Player; close it cleanly before starting the new video
      unawaited(ref.read(miniPlayerProvider.notifier).closeAndDispose());
    }

    // Initialize media_kit Player with 32 MB initial demuxer footprint (dynamically caches up to 128 MB)
    _player = Player(
      configuration: const PlayerConfiguration(bufferSize: 32 * 1024 * 1024),
    );
    _videoController = VideoController(
      _player,
      configuration: const VideoControllerConfiguration(
        enableHardwareAcceleration:
            true, // Hardware MediaCodec decoding on Android GPU
      ),
    );

    // Ensure subtitle styling is freshly synchronized from user preferences
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(subtitleStyleProvider.notifier).reloadFromSettings();
      }
    });

    _listenToPlayerStreams();
    _player.setVolume(_volume); // Explicitly ensure 100% base audio volume
    if ((_currentLocalVideoPath != null &&
            _currentLocalVideoPath!.isNotEmpty) ||
        (widget.localVideoPath != null && widget.localVideoPath!.isNotEmpty)) {
      _setupMpvOfflineOptions();
    } else {
      _setupMpvFastBufferOptions();
    }
    _initializeStreaming();
    _resetControlsTimer();
  }

  void _setNativeAutoPip(bool enabled) {
    if (!kIsWeb &&
        !Platform.environment.containsKey('FLUTTER_TEST') &&
        Platform.isAndroid &&
        !gIsTv) {
      try {
        _pipChannel.invokeMethod('setAutoPipEnabled', {'enabled': enabled});
      } catch (_) {}
    }
  }

  /// Initializes the secondary low-footprint preview player and video controller
  /// for rendering live scene frames inside the seekbar preview bubble.
  void _initPreviewPlayer() {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (_previewPlayer != null) return;
    try {
      _previewPlayer = Player(
        configuration: const PlayerConfiguration(
          muted: true,
          bufferSize: 8 * 1024 * 1024,
        ),
      );
      _previewVideoController = VideoController(
        _previewPlayer!,
        configuration: const VideoControllerConfiguration(
          width: 320,
          height: 180,
          enableHardwareAcceleration: false, // Software decoding avoids exhausting hardware decoder instances
        ),
      );
      _previewWidthSub?.cancel();
      _previewWidthSub = _previewPlayer!.stream.width.listen((w) {
        if ((w ?? 0) > 0 && !_previewHasVideoFrame && mounted) {
          setState(() => _previewHasVideoFrame = true);
        }
      });
      _setupMpvPreviewOptions();
    } catch (e) {
      debugPrint('[PlayerScreen] Failed to init preview player: $e');
    }
  }

  /// Sets up minimal decoding, lowest-bitrate HLS variant (`hls-bitrate=min`),
  /// muted audio, and instant keyframe seek options for real-time scrub/hover preview.
  Future<void> _setupMpvPreviewOptions() async {
    if (_previewPlayer == null) return;
    try {
      await _previewPlayer!.setVolume(0);
      await _previewPlayer!.setSubtitleTrack(SubtitleTrack.no());
      final mpv = (_previewPlayer!.platform as dynamic);
      const previewProps = <String, String>{
        'aid': 'no',
        'sid': 'no',
        'pause': 'yes',
        'hls-bitrate': 'min', // Pick lowest HLS rendition for ultra-fast thumbnail frame seeks
        'hr-seek': 'no', // Lightning-fast keyframe seek
        'cache': 'yes',
        'cache-secs': '8',
        'demuxer-readahead-secs': '8',
        'demuxer-max-bytes': '12582912', // 12 MB max preview buffer
        'demuxer-lavf-probesize': '262144',
        'demuxer-lavf-analyzeduration': '0.5',
        'force-seekable': 'yes',
        'hwdec': 'auto-safe',
      };
      for (final entry in previewProps.entries) {
        try {
          await mpv?.setProperty(entry.key, entry.value);
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('[PlayerScreen] setupMpvPreviewOptions error: $e');
    }
  }

  /// Lazily records the active media source for seekbar preview without opening
  /// a duplicate concurrent HLS connection during normal playback startup.
  Future<void> _syncPreviewMedia(Media media) async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    _pendingPreviewMedia = media;
    if (_lastPreviewMediaUri == media.uri) return;
    _lastPreviewMediaUri = null;
    if (_previewHasVideoFrame && mounted) {
      setState(() => _previewHasVideoFrame = false);
    } else {
      _previewHasVideoFrame = false;
    }
    // If preview player was already initialized (user already hovered/scrubbed),
    // update it in place; otherwise defer until the user touches/hovers the seekbar.
    if (_previewPlayer != null) {
      await _loadPreviewMediaNow(media);
    }
  }

  Future<void> _loadPreviewMediaNow(Media media) async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (_previewPlayer == null) {
      _initPreviewPlayer();
    }
    if (_previewPlayer == null) return;
    if (_lastPreviewMediaUri == media.uri) return;
    _lastPreviewMediaUri = media.uri;
    if (_previewHasVideoFrame && mounted) {
      setState(() => _previewHasVideoFrame = false);
    } else {
      _previewHasVideoFrame = false;
    }
    try {
      // Apply low-bitrate & keyframe options BEFORE open() so HLS picks the lightest variant
      await _setupMpvPreviewOptions();
      await _previewPlayer!.open(media, play: false);
      await _setupMpvPreviewOptions();
      // Prime first frame at current position so initial hover/scrub renders instantly
      if (_position > Duration.zero) {
        try {
          await _previewPlayer!.seek(_position);
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('[PlayerScreen] syncPreviewMedia error: $e');
    }
  }

  /// Seeks the preview player to the targeted seekbar scrub/hover position.
  void _onSeekPreviewChanged(Duration target, {bool immediate = false}) {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (_previewPlayer == null) {
      _initPreviewPlayer();
    }
    if (_previewPlayer == null) return;

    // Lazily load active media into preview player on first seekbar hover/scrub
    if (_lastPreviewMediaUri == null) {
      final candidate = _pendingPreviewMedia ??
          (_player.state.playlist.medias.isNotEmpty
              ? _player.state.playlist.medias.first
              : null);
      if (candidate != null) {
        unawaited(_loadPreviewMediaNow(candidate));
      }
    }

    if (_lastPreviewSeekTarget != null &&
        (_lastPreviewSeekTarget!.inSeconds - target.inSeconds).abs() == 0) {
      return;
    }

    final shouldRunImmediately = immediate || _lastPreviewSeekTarget == null;
    _previewSeekDebounce?.cancel();
    if (shouldRunImmediately) {
      _lastPreviewSeekTarget = target;
      try {
        _previewPlayer!.seek(target);
      } catch (_) {}
      return;
    }

    _previewSeekDebounce = Timer(const Duration(milliseconds: 70), () {
      if (!mounted || _previewPlayer == null) return;
      _lastPreviewSeekTarget = target;
      try {
        _previewPlayer!.seek(target);
      } catch (_) {}
    });
  }

  /// Sets up rock-solid offline HLS & container playback options in mpv, aligned
  /// with the proven online HLS sync profile (`ignore_editlist=1,fflags=+discardcorrupt+genpts`,
  /// NO `+igndts`, `cache-pause-initial=yes`, balanced 30s readahead, and `hr-seek=yes`).
  Future<void> _setupMpvOfflineOptions() async {
    try {
      final mpv = (_player.platform as dynamic);
      const offlineProps = <String, String>{
        'demuxer-lavf-analyzeduration': '2.0',
        'demuxer-lavf-o': 'ignore_editlist=1,fflags=+discardcorrupt+genpts',
        'cache': 'yes',
        'cache-pause': 'yes',
        'cache-pause-initial': 'yes',
        'cache-pause-wait': '1.0',
        'cache-secs': '30',
        'demuxer-readahead-secs': '30',
        'demuxer-max-bytes': '67108864', // 64 MB
        'demuxer-max-back-bytes': '16777216', // 16 MB
        'stream-buffer-size': '524288', // 512 KB
        'initial-audio-sync': 'yes',
        'video-sync': 'audio',
        'autosync': '30',
        'framedrop': 'vo',
        'hr-seek': 'yes',
        'hr-seek-framedrop': 'yes',
        'force-seekable': 'yes',
        'network-timeout': '10',
      };
      for (final entry in offlineProps.entries) {
        try {
          await mpv?.setProperty(entry.key, entry.value);
        } catch (_) {
          try {
            await mpv?.command(['set', entry.key, entry.value]);
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('[PlayerScreen] mpv offline options setup error: $e');
    }
  }

  /// Sets up balanced HLS demuxer buffering, PTS stability, reconnect, and A/V sync
  /// options in mpv so audio never buffers minutes ahead of video or resets video PTS to 00:00.
  Future<void> _setupMpvFastBufferOptions() async {
    try {
      final mpv = (_player.platform as dynamic);
      for (final entry in PlayerAvSyncConfig.onlineHlsMpvProperties.entries) {
        try {
          await mpv?.setProperty(entry.key, entry.value);
        } catch (_) {
          try {
            await mpv?.command(['set', entry.key, entry.value]);
          } catch (_) {}
        }
      }
      final preferredQuality =
          _currentQuality.isNotEmpty && _currentQuality != 'Offline'
              ? _currentQuality
              : SettingsService.getDefaultQuality();
      final hlsBitrate = PlayerAvSyncConfig.hlsBitrateForQuality(
        preferredQuality,
      );
      try {
        await mpv?.setProperty('hls-bitrate', hlsBitrate);
      } catch (_) {}
    } catch (e) {
      debugPrint('[PlayerScreen] mpv buffer setup error: $e');
    }
  }

  bool _isExiting = false;

  /// Shows a minimalist modal popup when exiting a movie near completion (<= 12 min remaining)
  Future<bool?> _showFinishedWatchingDialog() async {
    final s = ref.read(appStringsProvider);
    return showDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.75),
      builder: (ctx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 24,
          ),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 360),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.7),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  s.playerFinishedPromptTitle,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  s.playerFinishedPromptDesc(widget.title),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w400,
                    height: 1.35,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    // Option 1: Belum / Not Yet -> Continue Watching
                    Expanded(
                      child: TvFocusable(
                        onTap: () => Navigator.of(ctx).pop(false),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            s.playerFinishedOptionNo,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.85),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Option 2: Sudah / Done -> Completed
                    Expanded(
                      child: TvFocusable(
                        autofocus: true,
                        onTap: () => Navigator.of(ctx).pop(true),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            s.playerFinishedOptionYes,
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _startWatchPartyCatchUp(double rate) {
    if (_isHolding2x) return;
    _isWatchPartyCatchUpActive = true;
    if (_useNativePlayer) {
      _player.setRate(rate);
    } else {
      _webViewController?.runJavaScript(
        'var v = document.querySelector("video"); if (v) v.playbackRate = $rate;',
      );
    }
    _watchPartyCatchUpTimer?.cancel();
    _watchPartyCatchUpTimer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) {
        if (!mounted || !_isWatchPartyCatchUpActive) {
          _stopWatchPartyCatchUp();
          return;
        }
        final wp = ref.read(watchPartyProvider);
        final playback = wp.room?.playback;
        if (!wp.isInRoom ||
            playback == null ||
            !playback.isPlaying ||
            !_isPlaying) {
          _stopWatchPartyCatchUp();
          return;
        }
        final now = DateTime.now().millisecondsSinceEpoch;
        final elapsed = (now - playback.updatedAt) / 1000.0;
        final safeElapsed = elapsed > 0 ? elapsed : 0.0;
        final targetSec = playback.positionSeconds + safeElapsed;
        final currentSec = _position.inMilliseconds / 1000.0;
        final driftSec = targetSec - currentSec;
        if (driftSec.abs() <= 0.35 ||
            (rate > 1.0 && driftSec <= 0.2) ||
            (rate < 1.0 && driftSec >= -0.2)) {
          _stopWatchPartyCatchUp();
        }
      },
    );
  }

  void _stopWatchPartyCatchUp() {
    _watchPartyCatchUpTimer?.cancel();
    _watchPartyCatchUpTimer = null;
    if (!_isWatchPartyCatchUpActive) return;
    _isWatchPartyCatchUpActive = false;
    if (_isHolding2x) return;
    final restoreRate = _playbackSpeed;
    if (_useNativePlayer) {
      _player.setRate(restoreRate);
    } else {
      _webViewController?.runJavaScript(
        'var v = document.querySelector("video"); if (v) v.playbackRate = $restoreRate;',
      );
    }
  }

  String _getCurrentActiveSubtitleText() {
    final cues = ref.read(activeSubtitleCuesProvider);
    if (cues.isEmpty) return '';
    final syncOffsetMs = ref.read(subtitleStyleProvider).syncOffsetMs;
    final adjustedPos = _position - Duration(milliseconds: syncOffsetMs);
    for (final cue in cues) {
      if (adjustedPos >= cue.start && adjustedPos <= cue.end) {
        return cue.text.replaceAll(RegExp(r'<[^>]*>'), '').trim();
      }
    }
    return '';
  }

  void _openSceneBookmarkSheet(AppStrings s) {
    final mediaKey = SceneBookmarkService.buildMediaKey(
      tmdbId: _currentTmdbId ?? widget.tmdbId,
      imdbId: _currentImdbId ?? widget.imdbId,
      title: widget.title,
      season: _currentSeason,
      episode: _currentEpisode,
    );
    final episodeLabel = (_currentSeason != null && _currentEpisode != null)
        ? 'S${_currentSeason.toString().padLeft(2, '0')}E${_currentEpisode.toString().padLeft(2, '0')}'
        : null;
    final activeSubText = _getCurrentActiveSubtitleText();

    SceneBookmarkQuoteSheet.show(
      context,
      mediaKey: mediaKey,
      title: widget.title,
      episodeLabel: episodeLabel,
      currentPositionMs: _position.inMilliseconds,
      initialQuoteText: activeSubText,
      backdropPath: _currentBackdropPath ?? _currentPosterPath,
      s: s,
      onSeekTo: (targetDuration) {
        _position = targetDuration;
        _positionNotifier.value = targetDuration;
        if (_useNativePlayer) {
          _player.seek(targetDuration);
        } else {
          final targetSec = targetDuration.inMilliseconds / 1000.0;
          _webViewController?.runJavaScript(
            'var v = document.querySelector("video"); if (v) v.currentTime = $targetSec;',
          );
        }
      },
    );
  }

  Future<void> _handlePipAction() async {
    if (_isExiting || !_useNativePlayer || _isLoading || _streamNotFound) return;

    if (!kIsWeb &&
        !Platform.environment.containsKey('FLUTTER_TEST') &&
        Platform.isAndroid &&
        !gIsTv) {
      try {
        final entered = await _pipChannel.invokeMethod<bool>('enterPip');
        if (entered == true) return;
      } catch (e) {
        debugPrint('[PlayerScreen] Native enterPip note: $e');
      }
    }

    await _enterMiniPlayer();
  }

  /// Smoothly minimizes the active native player into the floating In-App Mini-Player
  /// without stopping, reloading, or resetting playback position/audio.
  Future<void> _enterMiniPlayer() async {
    if (_isExiting || !_useNativePlayer || _isLoading || _streamNotFound) return;
    _isExiting = true;
    _transferredToMiniPlayer = true;

    if (_isHolding2x) {
      _stopHold2xSpeed();
    }

    // Save current watch history checkpoint
    _saveWatchHistory(force: true);

    // Cancel local stream listeners before transferring ownership to MiniPlayerNotifier
    _controlsTimer?.cancel();
    _doubleTapFeedbackTimer?.cancel();
    _videoTrackRecoveryDebounce?.cancel();
    _avSyncMonitorTimer?.cancel();
    _previewSeekDebounce?.cancel();
    _previewWidthSub?.cancel();
    _previewWidthSub = null;
    _volumeIndicatorTimer?.cancel();
    _brightnessIndicatorTimer?.cancel();
    _lockedOverlayTimer?.cancel();
    _sleepTimer?.cancel();
    _watchPartyHostSyncTimer?.cancel();
    _watchPartyHostSyncTimer = null;
    _watchPartyCatchUpTimer?.cancel();
    _watchPartyCatchUpTimer = null;
    await _posSub?.cancel();
    await _durSub?.cancel();
    await _playingSub?.cancel();
    await _completedSub?.cancel();
    await _bufferingSub?.cancel();
    await _trackSub?.cancel();
    await _tracksSub?.cancel();
    _posSub = null;
    _durSub = null;
    _playingSub = null;
    _completedSub = null;
    _bufferingSub = null;
    _trackSub = null;
    _tracksSub = null;

    final activeCues = ref.read(activeSubtitleCuesProvider);
    ref.read(miniPlayerProvider.notifier).activateSession(
          MiniPlayerSession(
            player: _player,
            videoController: _videoController,
            magnetLink: widget.magnetLink,
            title: widget.title,
            imdbId: _currentImdbId ?? widget.imdbId,
            tmdbId: _currentTmdbId ?? widget.tmdbId,
            mediaType: widget.mediaType,
            season: _currentSeason,
            episode: _currentEpisode,
            episodeTitle: _currentEpisodeTitle,
            posterPath: _currentPosterPath ?? widget.posterPath,
            backdropPath: _currentBackdropPath ?? widget.backdropPath,
            localVideoPath: _currentLocalVideoPath ?? widget.localVideoPath,
            localSubtitlePath:
                _currentLocalSubtitlePath ?? widget.localSubtitlePath,
            overview: _currentOverview ?? widget.overview,
            position: _position,
            duration: _duration,
            isPlaying: _isPlaying,
            isBuffering: _isBuffering,
            volume: _volume,
            playbackSpeed: _playbackSpeed,
            currentQuality: _currentQuality,
            resolutionLabel: _resolutionLabel,
            currentServer: _currentServer,
            availableServers: _availableServers,
            availableSubtitles: _availableSubtitles,
            streamSubtitles: _streamSubtitles,
            selectedSubtitle: _selectedSubtitle,
            isSubtitleTranslated: _isSubtitleTranslated,
            customSubtitleCues: Map<String, List<SubtitleCue>>.from(
              _customSubtitleCues,
            ),
            activeCues: List<SubtitleCue>.from(activeCues),
          ),
        );

    _setNativeAutoPip(false);

    if (_isDesktopPlatform && _isDesktopFullScreen) {
      try {
        await windowManager.setFullScreen(false);
        _isDesktopFullScreen = false;
      } catch (_) {}
    }

    await restoreSystemUiAndOrientations(isTv: gIsTv);
    SystemChrome.setSystemUIOverlayStyle(
      CinevaEdgeToEdge.overlayStyleFor(
        AppColors.isLight ? Brightness.light : Brightness.dark,
      ),
    );
    _resetBrightness();

    if (mounted) {
      context.pop();
    }
  }

  Future<void> _handleExit({bool forceStop = false}) async {
    if (_isExiting) return;

    final isTv =
        widget.mediaType == 'tv' ||
        (_currentSeason != null && _currentEpisode != null);
    final durSecs = _duration.inSeconds;
    final posSecs = _position.inSeconds;
    final remainingSecs = durSecs - posSecs;

    bool? markCompletedOnExit;
    // Show confirmation modal for movies when remaining time <= 12 minutes (720 seconds)
    if (!forceStop &&
        !isTv &&
        durSecs > 180 &&
        remainingSecs <= (12 * 60) &&
        remainingSecs >= -30) {
      try {
        _player.pause();
      } catch (_) {}

      final result = await _showFinishedWatchingDialog();
      // If user dismissed dialog by tapping outside, resume playback and do not exit
      if (result == null) {
        try {
          _player.play();
        } catch (_) {}
        _setNativeAutoPip(true);
        return;
      }
      markCompletedOnExit = result;
    }

    _isExiting = true;
    _setNativeAutoPip(false);

    if (_isDesktopPlatform && _isDesktopFullScreen) {
      try {
        await windowManager.setFullScreen(false);
        _isDesktopFullScreen = false;
      } catch (_) {}
    }

    // 1. Instantly mute and stop native player audio to kill sound immediately
    try {
      await _player.setVolume(0.0);
      await _player.pause();
      await _player.stop();
    } catch (e) {
      debugPrint('[PlayerScreen] Error stopping native player on exit: $e');
    }

    // 2. Kill WebView playback & audio if web player fallback was active
    try {
      await _webViewController?.runJavaScript(
        'var v = document.querySelector("video"); if (v) { v.pause(); v.src = ""; v.load(); }',
      );
      await _webViewController?.loadRequest(Uri.parse('about:blank'));
    } catch (e) {
      debugPrint('[PlayerScreen] Error clearing webview on exit: $e');
    }

    // 3. Immediately restore form-factor orientation BEFORE popping
    await restoreSystemUiAndOrientations(isTv: gIsTv);
    SystemChrome.setSystemUIOverlayStyle(
      CinevaEdgeToEdge.overlayStyleFor(
        AppColors.isLight ? Brightness.light : Brightness.dark,
      ),
    );

    // 4. Force save watch history before popping
    _saveWatchHistory(force: true, markCompleted: markCompletedOnExit);

    // 5. Restore default system brightness
    _resetBrightness();

    // 6. Cleanup Watch Party: Auto-delete room if Host, or leave if Member
    try {
      final wp = ref.read(watchPartyProvider);
      if (wp.isInRoom) {
        if (wp.isHost) {
          await ref.read(watchPartyProvider.notifier).deleteRoom();
        } else {
          await ref.read(watchPartyProvider.notifier).leaveRoom();
        }
      }
    } catch (e) {
      debugPrint('[PlayerScreen] Watch Party exit error: $e');
    }

    // 7. Pop player route safely
    if (mounted) {
      context.pop();
    }
  }

  @override
  void dispose() {
    _ratingPromptSub?.cancel();
    RatingPromptService.unregisterPlayerScreenActive();
    unawaited(
      ScreenWakeLockService.release(ScreenWakeLockService.holderPlayer),
    );
    _dubbingScanGeneration++;
    _setNativeAutoPip(false);
    if (!_isExiting) {
      _saveWatchHistory(force: true);
    }
    _resetBrightness();

    // Safety net: ensure host watch party room is cleaned up
    try {
      final wp = ref.read(watchPartyProvider);
      if (wp.isInRoom) {
        if (wp.isHost) {
          ref.read(watchPartyProvider.notifier).deleteRoom();
        } else {
          ref.read(watchPartyProvider.notifier).leaveRoom();
        }
      }
    } catch (_) {}

    _controlsTimer?.cancel();
    _doubleTapFeedbackTimer?.cancel();
    _videoTrackRecoveryDebounce?.cancel();
    _avSyncMonitorTimer?.cancel();
    _previewSeekDebounce?.cancel();
    _previewWidthSub?.cancel();
    _previewWidthSub = null;
    _volumeIndicatorTimer?.cancel();
    _brightnessIndicatorTimer?.cancel();
    _lockedOverlayTimer?.cancel();
    _sleepTimer?.cancel();
    _watchPartyHostSyncTimer?.cancel();
    _watchPartyHostSyncTimer = null;
    _watchPartyCatchUpTimer?.cancel();
    _watchPartyCatchUpTimer = null;
    _posSub?.cancel();
    _durSub?.cancel();
    _playingSub?.cancel();
    _completedSub?.cancel();
    _bufferingSub?.cancel();
    _trackSub?.cancel();
    _tracksSub?.cancel();
    _positionNotifier.dispose();

    // Only stop and dispose _player if ownership was NOT transferred to MiniPlayerNotifier
    if (!_transferredToMiniPlayer) {
      try {
        _player.setVolume(0.0);
        _player.pause();
        _player.stop();
      } catch (_) {}

      try {
        _webViewController?.runJavaScript(
          'var v = document.querySelector("video"); if (v) { v.pause(); v.src = ""; v.load(); }',
        );
        _webViewController?.loadRequest(Uri.parse('about:blank'));
      } catch (_) {}

      _player.dispose();
    }

    try {
      _previewPlayer?.setVolume(0.0);
      _previewPlayer?.pause();
      _previewPlayer?.stop();
      _previewPlayer?.dispose();
    } catch (_) {}

    // Re-assert form-factor orientation as safety net
    restoreSystemUiAndOrientations(isTv: gIsTv);
    super.dispose();
  }

  String get _effectiveMediaType =>
      (_currentSeason != null || _currentEpisode != null)
          ? 'tv'
          : ((widget.mediaType ?? '').toLowerCase() == 'tv' ? 'tv' : 'movie');

  Future<void> _loadCommunitySkipIntroTiming() async {
    final tmdbId = widget.tmdbId ?? _currentTmdbId ?? 0;
    if (tmdbId <= 0) return;
    final fetched = await SkipIntroTimingService.fetchTiming(
      mediaType: _effectiveMediaType,
      tmdbId: tmdbId,
      season: _currentSeason ?? 0,
    );
    if (!mounted) return;
    setState(() {
      _communitySkipIntro = fetched;
      _skipIntroLoaded = true;
    });
  }

  bool get _canContributeSkipIntro {
    final tmdbId = widget.tmdbId ?? _currentTmdbId ?? 0;
    if (tmdbId <= 0 || !_skipIntroLoaded) return false;
    return SkipIntroTimingService.shouldAllowContribution(
      mediaType: _effectiveMediaType,
      tmdbId: tmdbId,
      hasCommunityTiming: _communitySkipIntro != null,
    );
  }

  Future<void> _handleSkipIntroTap() async {
    final target = _skipIntroEval.targetPosition;
    if (target <= Duration.zero) return;
    setState(() {
      _skipIntroDismissedForCurrentItem = true;
      _skipIntroEval = SkipIntroEvaluation.hidden;
    });
    try {
      await _player.seek(target);
      if (mounted) {
        setState(() {
          _position = target;
          _positionNotifier.value = target;
        });
      }
      _showToastSubtitle(
        '${ref.read(appStringsProvider).skipIntroLabel} → ${SkipIntroTimingService.formatTimestamp(target.inSeconds)}',
      );
    } catch (_) {}
  }

  Future<void> _loadCommunityNextEpisodeTiming() async {
    final tmdbId = widget.tmdbId ?? _currentTmdbId ?? 0;
    final season = _currentSeason;
    if (tmdbId <= 0 || season == null) return;
    final fetched = await NextEpisodeTimingService.fetchTimingForSeries(
      tmdbId: tmdbId,
      season: season,
    );
    if (!mounted) return;
    setState(() {
      _communityNextTiming = fetched;
      _communityTimingLoaded = true;
    });
  }

  int get _effectiveNextEpisodeLeadSeconds =>
      NextEpisodeTimingService.resolveEffectiveLeadSeconds(
        _communityNextTiming,
      );

  bool get _canPromptCommunityNextTiming {
    final tmdbId = widget.tmdbId ?? _currentTmdbId ?? 0;
    if (_currentSeason == null || tmdbId <= 0 || !_communityTimingLoaded) {
      return false;
    }
    return NextEpisodeTimingService.shouldPromptForSeries(
      tmdbId: tmdbId,
      hasCommunityTiming: _communityNextTiming != null,
    );
  }

  Future<void> _fetchOverviewIfNeeded() async {
    final isTv = _currentSeason != null || _currentEpisode != null;
    final needsTvEpInfo = isTv &&
        (_currentEpisodeName == null ||
            _currentEpisodeName!.trim().isEmpty ||
            !_tvSeasonMetadataLoaded ||
            _cachedOnlineNextEpisode == null);
    if (!needsTvEpInfo &&
        _currentOverview != null &&
        _currentOverview!.trim().isNotEmpty) {
      return;
    }
    final tmdbId = widget.tmdbId ?? _currentTmdbId;
    if (tmdbId == null || tmdbId == 0) return;

    try {
      final lang = ref.read(appLanguageProvider);
      final tmdbLang = lang.tmdbLanguageCode;
      final dio = DioClient.createTmdbClient();

      final isTv = _currentSeason != null || _currentEpisode != null;
      if (isTv && _currentSeason != null && _currentEpisode != null) {
        final curSeason = _currentSeason!;
        final curEpisode = _currentEpisode!;

        if (!_tvSeasonMetadataLoaded) {
          try {
            final tvRes = await dio.get(
              '/tv/$tmdbId',
              queryParameters: {'language': tmdbLang},
            );
            if (tvRes.statusCode == 200 && tvRes.data is Map) {
              final tvData = tvRes.data as Map<String, dynamic>;
              final rawSeasons = tvData['seasons'];
              final counts = <int, int>{};
              if (rawSeasons is List) {
                for (final entry in rawSeasons) {
                  if (entry is Map) {
                    final sn = (entry['season_number'] as num?)?.toInt() ?? 0;
                    final epCount = (entry['episode_count'] as num?)?.toInt() ?? 0;
                    if (sn > 0 && epCount > 0) {
                      counts[sn] = epCount;
                    }
                  }
                }
              }
              if (mounted) {
                setState(() {
                  _tvSeasonEpisodeCounts = counts;
                  _tvSeasonMetadataLoaded = true;
                });
              }
            }
          } catch (_) {}
        }

        final res = await dio.get(
          '/tv/$tmdbId/season/$curSeason/episode/$curEpisode',
          queryParameters: {'language': tmdbLang},
        );
        if (res.statusCode == 200 && res.data is Map) {
          final data = res.data as Map<String, dynamic>;
          final epOverview = (data['overview'] as String? ?? '').trim();
          final epName = data['name'] as String?;
          final epStill = data['still_path'] as String?;
          if (mounted) {
            setState(() {
              if (epOverview.isNotEmpty) _currentOverview = epOverview;
              if (epName != null && epName.isNotEmpty) {
                _currentEpisodeTitle =
                    'S$curSeason:E$curEpisode $epName';
                _currentEpisodeName = epName.trim();
              }
              if (epStill != null && epStill.isNotEmpty) {
                _currentBackdropPath = epStill;
              }
            });
          }
        }

        if (_tvSeasonMetadataLoaded) {
          final nextCoords =
              OfflineNextEpisodeResolver.resolveOnlineNextCoordinates(
            currentSeason: curSeason,
            currentEpisode: curEpisode,
            seasonEpisodeCounts: _tvSeasonEpisodeCounts,
          );
          if (nextCoords == null) {
            if (mounted) {
              setState(() => _cachedOnlineNextEpisode = null);
            }
          } else {
            String nextTitle = 'Episode ${nextCoords.episode}';
            String? nextStill =
                _currentBackdropPath ?? widget.backdropPath ?? widget.posterPath;
            try {
              final nextRes = await dio.get(
                '/tv/$tmdbId/season/${nextCoords.season}/episode/${nextCoords.episode}',
                queryParameters: {'language': tmdbLang},
              );
              if (nextRes.statusCode == 200 && nextRes.data is Map) {
                final nextData = nextRes.data as Map<String, dynamic>;
                final rawName = (nextData['name'] as String? ?? '').trim();
                final rawStill = (nextData['still_path'] as String? ?? '').trim();
                if (rawName.isNotEmpty) nextTitle = rawName;
                if (rawStill.isNotEmpty) nextStill = rawStill;
              }
            } catch (_) {}
            if (mounted &&
                _currentSeason == curSeason &&
                _currentEpisode == curEpisode) {
              setState(() {
                _cachedOnlineNextEpisode = NextEpisodeCandidate(
                  season: nextCoords.season,
                  episode: nextCoords.episode,
                  title: nextTitle,
                  stillPath: nextStill,
                  isOffline: false,
                );
              });
            }
          }
        }
      } else {
        final endpoint = isTv ? '/tv/$tmdbId' : '/movie/$tmdbId';
        final res = await dio.get(
          endpoint,
          queryParameters: {'language': tmdbLang},
        );
        if (res.statusCode == 200 && res.data is Map) {
          final data = res.data as Map<String, dynamic>;
          final ov = (data['overview'] as String? ?? '').trim();
          final backdrop = data['backdrop_path'] as String?;
          final poster = data['poster_path'] as String?;
          if (mounted) {
            setState(() {
              if (ov.isNotEmpty) _currentOverview = ov;
              if (backdrop != null && backdrop.isNotEmpty) {
                _currentBackdropPath = backdrop;
              }
              if (poster != null && poster.isNotEmpty) {
                _currentPosterPath = poster;
              }
            });
          }
        }
      }
    } catch (_) {}
  }

  int? _getSavedPositionMs() {
    if (widget.tmdbId == null) return null;
    final mediaType =
        widget.mediaType ?? (_currentSeason != null ? 'tv' : 'movie');
    final repo = ref.read(watchHistoryRepositoryProvider);
    final item = repo.getItem(
      mediaType,
      widget.tmdbId!,
      season: _currentSeason,
      episode: _currentEpisode,
    );
    if (item != null && !item.isCompleted && item.positionMs > 5000) {
      if (mediaType == 'tv') {
        if (item.season == _currentSeason && item.episode == _currentEpisode) {
          return item.positionMs;
        }
      } else {
        return item.positionMs;
      }
    }
    return null;
  }

  void _saveWatchHistory({bool force = false, bool? markCompleted}) {
    if (_isSwitchingEpisode && markCompleted != true) return;
    if (_isSwitchingQuality && markCompleted != true) return;
    if (_isExiting && markCompleted == null && !force) return;

    final tmdbId = widget.tmdbId;
    if (tmdbId == null || tmdbId == 0) return;

    var posMs = _position.inMilliseconds;
    final durMs = _duration.inMilliseconds;
    if (durMs <= 0 || (posMs < 3000 && markCompleted != true)) return;

    final mediaType = (_currentSeason != null || _currentEpisode != null)
        ? 'tv'
        : (widget.mediaType ?? 'movie');
    final isTv = mediaType == 'tv';

    bool isCompleted;
    if (markCompleted != null) {
      isCompleted = markCompleted;
      if (isCompleted) {
        posMs = durMs > 0
            ? durMs
            : posMs; // 100% completion ensures isInProgress is false
      } else if ((posMs / durMs) >= 0.95) {
        // If user explicitly says not yet completed ("Belum") for movie, clamp to ~94% so it remains in Continue Watching
        posMs = (durMs * 0.94).toInt();
      }
    } else if (isTv) {
      final remainingSecs = (_duration - _position).inSeconds;
      isCompleted =
          (posMs / durMs) >= 0.92 ||
          (_duration.inSeconds > 30 && remainingSecs <= 60);
    } else {
      isCompleted = (posMs / durMs) >= 0.95;
    }

    final item = WatchHistoryItem(
      id: tmdbId,
      mediaType: mediaType,
      title: widget.title,
      episodeTitle: _currentEpisodeTitle ?? widget.episodeTitle,
      season: _currentSeason,
      episode: _currentEpisode,
      imdbId: widget.imdbId,
      posterPath: widget.posterPath,
      backdropPath: widget.backdropPath,
      positionMs: posMs,
      durationMs: durMs,
      lastWatchedAt: DateTime.now(),
      isCompleted: isCompleted,
    );

    _lastHistorySaveTime = DateTime.now();
    ref.read(watchHistoryProvider.notifier).saveProgress(item);

    try {
      if (isCompleted) {
        ref.read(deviceHandoffProvider.notifier).clearActivePlayback();
      } else {
        ref.read(deviceHandoffProvider.notifier).updateActivePlayback(
              title: widget.title,
              mediaType: mediaType,
              tmdbId: tmdbId,
              imdbId: widget.imdbId,
              season: _currentSeason,
              episode: _currentEpisode,
              episodeTitle: _currentEpisodeTitle ?? widget.episodeTitle,
              posterPath: widget.posterPath,
              backdropPath: widget.backdropPath,
              positionSeconds: (posMs / 1000).toInt(),
              durationSeconds: (durMs / 1000).toInt(),
              isCompleted: false,
            );
      }
    } catch (_) {}
  }

  void _listenToPlayerStreams() {
    _posSub = _player.stream.position.listen((pos) {
      // While switching quality, ignore momentary 0s updates to prevent seekbar flickering
      if (_isSwitchingQuality && _qualityRestorePos != null) {
        if (pos.inSeconds < 1 && _qualityRestorePos!.inSeconds > 2) {
          return;
        }
      }

      _position = pos;
      _positionNotifier.value = pos;

      // Immediately dismiss initial loading spinner as soon as first video frames play
      if ((_isLoading || _isBuffering) && pos.inMilliseconds > 0) {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _isBuffering = false;
          });
        }
      }

      // Restore position once video duration is known and playback starts
      if (!_hasRestoredPosition &&
          _duration.inMilliseconds > 0 &&
          pos.inMilliseconds > 0) {
        _hasRestoredPosition = true;
        final resumeMs = _initialPositionMs ?? _getSavedPositionMs();
        if (resumeMs != null &&
            resumeMs > 5000 &&
            resumeMs < _duration.inMilliseconds - 10000) {
          debugPrint('[PlayerScreen] Resuming playback at ${resumeMs}ms');
          _player.seek(Duration(milliseconds: resumeMs));
        }
      }

      // ── Sleep Timer: End of Episode / Movie Check ──
      if (_sleepAtEndOfEpisode &&
          !_hasTriggeredEndOfEpisodeSleep &&
          _duration.inSeconds > 30) {
        final rem = (_duration - pos).inSeconds;
        if (rem <= 2 && rem >= 0) {
          _hasTriggeredEndOfEpisodeSleep = true;
          _triggerSleepTimerPause(markEpisodeCompleted: true);
          return;
        }
      }

      final skipEval = SkipIntroTimingService.evaluate(
        enabled: SettingsService.getSkipIntroEnabled(),
        position: pos,
        duration: _duration,
        communityTiming: _communitySkipIntro,
        dismissedForCurrentItem: _skipIntroDismissedForCurrentItem,
      );
      if (skipEval.visible != _skipIntroEval.visible ||
          (skipEval.visible &&
              (skipEval.isCommunity != _skipIntroEval.isCommunity ||
                  skipEval.targetPosition != _skipIntroEval.targetPosition))) {
        if (mounted) {
          setState(() => _skipIntroEval = skipEval);
        }
      }

      final isTv = _currentSeason != null && _currentEpisode != null;
      if (isTv && _duration.inSeconds > 30) {
        final nextCandidate = _resolveNextEpisodeCandidate();
        if (nextCandidate == null) {
          if (_nextEpisodeButtonVisible && mounted) {
            setState(() {
              _nextEpisodeCountdownSecs = null;
              _nextEpisodeButtonVisible = false;
            });
          }
        } else {
          final remainingSecs = (_duration - pos).inSeconds;
          final autoPlayEnabled = SettingsService.getAutoPlayNextEpisode();
          final leadSecs = _effectiveNextEpisodeLeadSeconds;

          if (_canPromptCommunityNextTiming &&
              !_hasPromptedNextTimingInSession &&
              !_isSidePanelOpen &&
              !_showGestureTutorial &&
              _duration.inSeconds >= 120 &&
              (pos.inSeconds / _duration.inSeconds) >= 0.70) {
            _hasPromptedNextTimingInSession = true;
            _openSidePanel(_SidePanelPage.nextEpisodeTiming);
          }

          if (remainingSecs > leadSecs + 2) {
            if (_hasAutoPlayedNext) _hasAutoPlayedNext = false;
            if (_autoPlayCancelledForCurrentEpisode) {
              _autoPlayCancelledForCurrentEpisode = false;
            }
            if (_nextEpisodeCountdownSecs != null && mounted) {
              setState(() => _nextEpisodeCountdownSecs = null);
            }
          }

          if (autoPlayEnabled &&
              !_autoPlayCancelledForCurrentEpisode &&
              !_sleepAtEndOfEpisode) {
            final remainingMs = (_duration - pos).inMilliseconds;
            if (remainingMs <= 600 &&
                remainingMs >= -5000 &&
                !_hasAutoPlayedNext &&
                !_isSwitchingEpisode) {
              _hasAutoPlayedNext = true;
              if (mounted) {
                setState(() {
                  _nextEpisodeCountdownSecs = null;
                  _nextEpisodeButtonVisible = false;
                });
              }
              _playNextEpisode();
            } else if (remainingSecs <= 10 &&
                remainingSecs > 0 &&
                !_hasAutoPlayedNext &&
                !_isSwitchingEpisode) {
              final clampedCountdown = remainingSecs.clamp(1, 10);
              if ((_nextEpisodeCountdownSecs != clampedCountdown ||
                      !_nextEpisodeButtonVisible) &&
                  mounted) {
                setState(() {
                  _nextEpisodeCountdownSecs = clampedCountdown;
                  _nextEpisodeButtonVisible = true;
                });
              }
            } else if (remainingSecs <= leadSecs &&
                remainingSecs > 10 &&
                !_isSwitchingEpisode) {
              if ((!_nextEpisodeButtonVisible ||
                      _nextEpisodeCountdownSecs != null) &&
                  mounted) {
                setState(() {
                  _nextEpisodeCountdownSecs = null;
                  _nextEpisodeButtonVisible = true;
                });
              }
            } else if (remainingSecs > leadSecs && _nextEpisodeButtonVisible) {
              if (mounted) {
                setState(() {
                  _nextEpisodeCountdownSecs = null;
                  _nextEpisodeButtonVisible = false;
                });
              }
            }
          } else {
            final inManualWindow =
                remainingSecs <= leadSecs && remainingSecs >= 0;
            if (inManualWindow && !_isSwitchingEpisode) {
              if ((!_nextEpisodeButtonVisible ||
                      _nextEpisodeCountdownSecs != null) &&
                  mounted) {
                setState(() {
                  _nextEpisodeCountdownSecs = null;
                  _nextEpisodeButtonVisible = true;
                });
              }
            } else if (_nextEpisodeButtonVisible && mounted) {
              setState(() {
                _nextEpisodeCountdownSecs = null;
                _nextEpisodeButtonVisible = false;
              });
            }
          }
        }
      }

      // Save watch history periodically every 5 seconds
      if (!_isSwitchingEpisode && !_isExiting) {
        final now = DateTime.now();
        if (now.difference(_lastHistorySaveTime).inSeconds >= 5) {
          _lastHistorySaveTime = now;
          _saveWatchHistory();
        }
      }
    });
    _durSub = _player.stream.duration.listen((dur) {
      if (mounted && _duration != dur) setState(() => _duration = dur);
    });
    _playingSub = _player.stream.playing.listen((playing) {
      // Strictly keep playback paused while the Live Control Tutorial is open
      // (catches async player.open(play: true) or late demuxer starts).
      if (_showGestureTutorial && playing) {
        try {
          _player.pause();
        } catch (_) {}
        return;
      }
      if (mounted && _isPlaying != playing) {
        setState(() {
          _isPlaying = playing;
          if (playing && _isLoading) _isLoading = false;
          if (playing && _isBuffering) _isBuffering = false;
        });
      }
    });
    _completedSub = _player.stream.completed.listen((completed) {
      if (!completed || !mounted) return;
      final isTv = _currentSeason != null && _currentEpisode != null;
      if (!isTv || _duration.inSeconds <= 30) return;
      if (!SettingsService.getAutoPlayNextEpisode() ||
          _autoPlayCancelledForCurrentEpisode ||
          _sleepAtEndOfEpisode ||
          _hasAutoPlayedNext ||
          _isSwitchingEpisode) {
        return;
      }
      if (_resolveNextEpisodeCandidate() == null) return;
      _hasAutoPlayedNext = true;
      setState(() {
        _nextEpisodeCountdownSecs = null;
        _nextEpisodeButtonVisible = false;
      });
      _playNextEpisode();
    });
    _bufferingSub = _player.stream.buffering.listen((buffering) {
      final isOffline =
          (_currentLocalVideoPath != null &&
              _currentLocalVideoPath!.isNotEmpty) ||
          (widget.localVideoPath != null && widget.localVideoPath!.isNotEmpty);
      if (isOffline) {
        // Offline playback: never show full-screen buffering spinner unless player is completely stopped/not playing
        final shouldBuffer = buffering && !_isPlaying;
        if (mounted && _isBuffering != shouldBuffer) {
          setState(() => _isBuffering = shouldBuffer);
        }
        return;
      }
      if (mounted && _isBuffering != buffering) {
        setState(() => _isBuffering = buffering);
      }
    });
    _trackSub = _player.stream.track.listen((track) {
      // libmpv auto-detects internal stream subtitles and selects one by default.
      // We force internal mpv subtitles to be disabled at all times so that only
      // Cineva's CustomSubtitleOverlay renders on top with custom opacity, sync, and translation.
      if (track.subtitle != SubtitleTrack.no()) {
        _player.setSubtitleTrack(SubtitleTrack.no());
      }
      // Debounced video track recovery: brief HLS segment transitions can transiently
      // report VideoTrack.no(); re-selecting immediately without a sync seek resets
      // ONLY video to 00:00 while audio keeps playing.
      if (track.video == VideoTrack.no() &&
          _player.state.tracks.video.isNotEmpty) {
        _scheduleVideoTrackRecovery();
      } else {
        _videoTrackRecoveryDebounce?.cancel();
      }
      if (mounted) {
        setState(() {});
      }
    });
    _tracksSub = _player.stream.tracks.listen((tracks) {
      if (tracks.video.isNotEmpty) {
        final isOfflinePlayback = _currentQuality == 'Offline' ||
            (_currentLocalVideoPath != null &&
                _currentLocalVideoPath!.isNotEmpty) ||
            (widget.localVideoPath != null && widget.localVideoPath!.isNotEmpty);
        if (!_hasAppliedDefaultQuality) {
          _hasAppliedDefaultQuality = true;
          if (!isOfflinePlayback) {
            final targetQuality =
                _currentQuality.isNotEmpty && _currentQuality != 'Offline'
                    ? _currentQuality
                    : SettingsService.getDefaultQuality();
            if (targetQuality != 'Auto') {
              _selectQualityTrack(targetQuality);
            } else if (_player.state.track.video == VideoTrack.no()) {
              _scheduleVideoTrackRecovery();
            }
          } else if (_player.state.track.video == VideoTrack.no()) {
            _scheduleVideoTrackRecovery();
          }
        } else if (_player.state.track.video == VideoTrack.no()) {
          _scheduleVideoTrackRecovery();
        }
      }
      if (tracks.audio.isNotEmpty) {
        _refreshEmbeddedAudioOptions();
      }
    });
    _startAvSyncMonitor();
  }

  /// Debounced video-track recovery that ALWAYS re-syncs both video & audio
  /// demuxers back to `_position` so video never restarts at 00:00 behind audio.
  void _scheduleVideoTrackRecovery() {
    _videoTrackRecoveryDebounce?.cancel();
    _videoTrackRecoveryDebounce = Timer(const Duration(milliseconds: 350), () async {
      if (!mounted ||
          _isExiting ||
          _isSwitchingQuality ||
          _isSwitchingAudioStream ||
          !_useNativePlayer) {
        return;
      }
      if (_player.state.track.video != VideoTrack.no() ||
          _player.state.tracks.video.isEmpty) {
        return;
      }
      final savedPos = _position;
      final wasPlaying = _isPlaying;
      debugPrint(
        '[PlayerScreen] Restoring dropped video track at ${savedPos.inSeconds}s',
      );
      try {
        await _player.setVideoTrack(VideoTrack.auto());
        if (savedPos > const Duration(seconds: 1)) {
          await Future.delayed(const Duration(milliseconds: 140));
          if (!mounted || _isExiting) return;
          await _player.seek(savedPos);
          if (wasPlaying) {
            await _player.play();
          }
        }
      } catch (e) {
        debugPrint('[PlayerScreen] Video track recovery error: $e');
      }
    });
  }

  /// Lightweight periodic `avsync` drift guard: if a broken upstream HLS server
  /// causes video PTS to split >= 2.5s away from audio PTS (e.g. video resetting
  /// to 00:00 and fast-forwarding at ~1.25x), immediately snaps both tracks back
  /// into 0.00s lockstep via a single seek.
  void _startAvSyncMonitor() {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    _avSyncMonitorTimer?.cancel();
    _avSyncMonitorTimer = Timer.periodic(
      const Duration(milliseconds: 2500),
      (_) async {
        if (!mounted ||
            _isExiting ||
            !_useNativePlayer ||
            _isLoading ||
            _showGestureTutorial ||
            _isResyncingAvDrift) {
          return;
        }
        try {
          final mpv = (_player.platform as dynamic);
          final rawSync = await mpv?.getProperty('avsync');
          final avSyncSecs = double.tryParse('${rawSync ?? ''}');
          final now = DateTime.now();
          if (PlayerAvSyncConfig.shouldTriggerAvDesyncResync(
            avSyncSeconds: avSyncSecs,
            isPlaying: _isPlaying,
            isBuffering: _isBuffering,
            isSwitchingQuality: _isSwitchingQuality,
            isSwitchingAudio: _isSwitchingAudioStream,
            isScrubbing: _isScrubbingTouch,
            position: _position,
            lastResyncAt: _lastAvDesyncResyncAt,
            now: now,
          )) {
            _isResyncingAvDrift = true;
            _lastAvDesyncResyncAt = now;
            final targetPos = _position;
            debugPrint(
              '[PlayerScreen] Detected HLS A/V drift (${avSyncSecs?.toStringAsFixed(2)}s) -> snapping back to ${targetPos.inSeconds}s',
            );
            try {
              await _player.seek(targetPos);
            } finally {
              _isResyncingAvDrift = false;
            }
          }
        } catch (_) {
          _isResyncingAvDrift = false;
        }
      },
    );
  }

  Future<void> _loadSubtitles() async {
    final prefLang =
        SettingsService.getDefaultSubtitleLang(); // 'id', 'en', 'off'
    if (prefLang == 'off') {
      debugPrint('[PlayerScreen] Subtitle preference is OFF');
      ref.read(activeSubtitleCuesProvider.notifier).state = [];
      await _player.setSubtitleTrack(SubtitleTrack.no());
      return;
    }

    try {
      final allSubs = <SubtitleInfo>[];

      // 1. Add stream subtitles from VixSrc (exact sync, hosted on CDN, 100% reliable)
      if (_streamSubtitles.isNotEmpty) {
        allSubs.addAll(_streamSubtitles);
      }

      // 2. Add external subtitles from OpenSubtitles if IMDb ID available
      if (widget.imdbId != null && widget.imdbId!.isNotEmpty) {
        final subService = ref.read(subtitleServiceProvider);
        final queryLang = prefLang == 'en' ? 'en' : '$prefLang,en,id';
        final subs = await subService.searchByImdbId(
          widget.imdbId!,
          language: queryLang,
          seasonNumber: _currentSeason,
          episodeNumber: _currentEpisode,
        );
        allSubs.addAll(subs);
      }

      if (!mounted) return;
      setState(() => _availableSubtitles = allSubs);

      if (allSubs.isEmpty) {
        debugPrint('[PlayerScreen] No subtitles found anywhere');
        return;
      }

      // Priority 1: Check if native subtitle in preferred language is found
      final nativeSub = allSubs
          .where((s) => s.language.toLowerCase() == prefLang.toLowerCase())
          .firstOrNull;
      if (nativeSub != null) {
        debugPrint(
          '[PlayerScreen] Native ${nativeSub.languageName} subtitle found: ${nativeSub.fileName}',
        );
        final success = await _applySubtitle(nativeSub);
        if (success) {
          final s = ref.read(appStringsProvider);
          _showToastSubtitle(s.playerSubActiveToast(nativeSub.languageName));
          return;
        }
        debugPrint(
          '[PlayerScreen] Native subtitle download failed, falling back to auto-translation...',
        );
      }

      // Priority 2: Fallback to English / available track + Auto-translate
      final autoTranslate = SettingsService.getAutoTranslate();
      final fallbackSub =
          _streamSubtitles
              .where((s) => s.language.toLowerCase() == 'en')
              .firstOrNull ??
          allSubs.where((s) => s.language.toLowerCase() == 'en').firstOrNull ??
          allSubs.first;
      debugPrint(
        '[PlayerScreen] Fallback to ${fallbackSub.languageName} (Target: $prefLang, Auto-translate: $autoTranslate)',
      );

      final s = ref.read(appStringsProvider);
      if (autoTranslate &&
          prefLang.toLowerCase() != fallbackSub.language.toLowerCase()) {
        final target = _getTargetTranslateLang();
        final translated = await _applyAndAutoTranslateSubtitle(
          fallbackSub,
          targetLang: target,
        );
        if (!translated) {
          await _applySubtitle(fallbackSub);
          _showToastSubtitle(s.playerSubActiveToast(fallbackSub.languageName));
        }
      } else {
        await _applySubtitle(fallbackSub);
        _showToastSubtitle(s.playerSubActiveToast(fallbackSub.languageName));
      }
    } catch (e) {
      debugPrint('[PlayerScreen] Subtitle load error: $e');
    }
  }

  Future<bool> _applySubtitle(SubtitleInfo sub) async {
    setState(() {
      _selectedSubtitle = sub;
      _isSubtitleTranslated = false;
    });
    try {
      // Ensure media_kit internal subtitle renderer is completely disabled!
      await _player.setSubtitleTrack(SubtitleTrack.no());

      // 1. In-memory custom uploaded subtitle
      if (_customSubtitleCues.containsKey(sub.id)) {
        ref.read(activeSubtitleCuesProvider.notifier).state =
            _customSubtitleCues[sub.id]!;
        return true;
      }

      // 2. Local file path (custom uploaded or offline downloaded subtitle)
      if (sub.downloadUrl != null &&
          !sub.downloadUrl!.startsWith('http://') &&
          !sub.downloadUrl!.startsWith('https://')) {
        final localFile = File(sub.downloadUrl!);
        if (await localFile.exists()) {
          final bytes = await localFile.readAsBytes();
          String content;
          try {
            content = utf8.decode(bytes);
          } catch (_) {
            content = latin1.decode(bytes);
          }
          final cues = SubtitleCue.parseSrt(content);
          if (cues.isNotEmpty) {
            final refinedCues = cues
                .map(
                  (c) => SubtitleCue(
                    start: c.start,
                    end: c.end,
                    text: sub.language.toLowerCase() == 'id'
                        ? SubtitleTranslatorService.balanceSubtitleLines(
                            SubtitleTranslatorService.smartFormatIndonesianSubtitle(
                              SubtitleTranslatorService.refineIndonesianPronouns(
                                c.text,
                              ),
                            ),
                          )
                        : SubtitleTranslatorService.balanceSubtitleLines(
                            SubtitleTranslatorService.fixAbbreviations(c.text),
                          ),
                  ),
                )
                .toList();
            _customSubtitleCues[sub.id] = refinedCues;
            ref.read(activeSubtitleCuesProvider.notifier).state = refinedCues;
            return true;
          }
        }
      }

      // 3. Online stream / OpenSubtitles download
      final subService = ref.read(subtitleServiceProvider);
      final downloadUrl =
          (sub.downloadUrl != null && sub.downloadUrl!.isNotEmpty)
          ? sub.downloadUrl
          : await subService.getDownloadUrl(sub.id);
      if (downloadUrl != null) {
        final content = await subService.downloadSubtitleContent(downloadUrl);
        if (content != null && mounted) {
          final cues = SubtitleCue.parseSrt(content);
          if (cues.isNotEmpty) {
            final refinedCues = cues
                .map(
                  (c) => SubtitleCue(
                    start: c.start,
                    end: c.end,
                    text: sub.language.toLowerCase() == 'id'
                        ? SubtitleTranslatorService.balanceSubtitleLines(
                            SubtitleTranslatorService.smartFormatIndonesianSubtitle(
                              SubtitleTranslatorService.refineIndonesianPronouns(
                                c.text,
                              ),
                            ),
                          )
                        : SubtitleTranslatorService.balanceSubtitleLines(
                            SubtitleTranslatorService.fixAbbreviations(c.text),
                          ),
                  ),
                )
                .toList();
            ref.read(activeSubtitleCuesProvider.notifier).state = refinedCues;
            return true;
          }
        }
      }
    } catch (e) {
      debugPrint('[PlayerScreen] Failed to apply subtitle: $e');
    }
    return false;
  }

  Future<void> _pickAndUploadSubtitle() async {
    _resetControlsTimer();
    final s = ref.read(appStringsProvider);
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: s.playerUploadSubtitle,
        type: FileType.custom,
        allowedExtensions: ['srt', 'vtt', 'sub', 'txt', 'ass'],
      );

      if (file == null) {
        return;
      }

      final bytes = await file.readAsBytes();
      String? content;
      try {
        content = utf8.decode(bytes);
      } catch (_) {
        content = latin1.decode(bytes);
      }

      if (content.trim().isEmpty) {
        _showToastSubtitle(s.playerUploadSubtitleEmpty);
        return;
      }

      final cues = SubtitleCue.parseSrt(content);
      if (cues.isEmpty) {
        _showToastSubtitle(s.playerUploadSubtitleEmpty);
        return;
      }

      final refinedCues = cues.map((c) {
        return SubtitleCue(
          start: c.start,
          end: c.end,
          text: SubtitleTranslatorService.balanceSubtitleLines(c.text),
        );
      }).toList();

      final cleanName = file.name.isNotEmpty
          ? file.name
          : 'custom_${DateTime.now().millisecondsSinceEpoch}.srt';

      final customSub = SubtitleInfo(
        id: 'uploaded_${DateTime.now().millisecondsSinceEpoch}',
        language: 'custom',
        languageName: s.playerCustomSubtitleTag,
        fileName: cleanName,
        downloadCount: 1,
        downloadUrl: file.path,
      );

      _customSubtitleCues[customSub.id] = refinedCues;
      ref.read(activeSubtitleCuesProvider.notifier).state = refinedCues;

      await _player.setSubtitleTrack(SubtitleTrack.no());

      if (mounted) {
        setState(() {
          _availableSubtitles.removeWhere((item) => item.id == customSub.id);
          _availableSubtitles.insert(0, customSub);
          _selectedSubtitle = customSub;
          _isSubtitleTranslated = false;
        });
        _showToastSubtitle('${s.playerUploadSubtitleSuccess}: $cleanName');
      }
    } catch (e) {
      debugPrint('[PlayerScreen] Failed to pick custom subtitle: $e');
      if (mounted) {
        _showToastSubtitle(s.playerUploadSubtitleFailed);
      }
    }
  }

  Future<bool> _applyAndAutoTranslateSubtitle(
    SubtitleInfo sub, {
    String? targetLang,
  }) async {
    setState(() {
      _selectedSubtitle = sub;
      _isAutoTranslating = true;
      _translationProgress = 0.0;
    });

    final s = ref.read(appStringsProvider);
    try {
      // Ensure media_kit internal subtitle renderer is completely disabled!
      await _player.setSubtitleTrack(SubtitleTrack.no());

      List<SubtitleCue> originalCues = [];
      if (_customSubtitleCues.containsKey(sub.id)) {
        originalCues = _customSubtitleCues[sub.id]!;
      } else if (sub.downloadUrl != null &&
          !sub.downloadUrl!.startsWith('http://') &&
          !sub.downloadUrl!.startsWith('https://')) {
        final localFile = File(sub.downloadUrl!);
        if (await localFile.exists()) {
          final bytes = await localFile.readAsBytes();
          String content;
          try {
            content = utf8.decode(bytes);
          } catch (_) {
            content = latin1.decode(bytes);
          }
          originalCues = SubtitleCue.parseSrt(content);
        }
      } else {
        final subService = ref.read(subtitleServiceProvider);
        final downloadUrl =
            (sub.downloadUrl != null && sub.downloadUrl!.isNotEmpty)
            ? sub.downloadUrl
            : await subService.getDownloadUrl(sub.id);
        if (downloadUrl != null) {
          final content = await subService.downloadSubtitleContent(downloadUrl);
          if (content != null && mounted) {
            originalCues = SubtitleCue.parseSrt(content);
          }
        }
      }

      if (originalCues.isNotEmpty) {
        // Immediately show original cues with line balancing while background translating
        final balancedOriginalCues = originalCues
            .map(
              (c) => SubtitleCue(
                start: c.start,
                end: c.end,
                text: SubtitleTranslatorService.balanceSubtitleLines(
                  SubtitleTranslatorService.fixAbbreviations(c.text),
                ),
              ),
            )
            .toList();
        ref.read(activeSubtitleCuesProvider.notifier).state =
            balancedOriginalCues;

        final targetLanguage = (targetLang ?? _getTargetTranslateLang())
            .toLowerCase();
        final translator = ref.read(subtitleTranslatorServiceProvider);
        final cacheKey =
            'sub_${widget.imdbId ?? widget.tmdbId}_auto_${targetLanguage}_${sub.id.hashCode}_s${_currentSeason ?? 0}_e${_currentEpisode ?? 0}';

        final translatedCues = await translator.translateCues(
          cues: originalCues,
          cacheKey: cacheKey,
          targetLang: targetLanguage,
          onProgress: (p) {
            if (mounted && _activePopup == _PlayerMiniPopup.subtitle) {
              setState(() => _translationProgress = p);
            }
          },
        );

        if (mounted && translatedCues.isNotEmpty) {
          ref.read(activeSubtitleCuesProvider.notifier).state =
              translatedCues;
          setState(() {
            _isAutoTranslating = false;
            _isSubtitleTranslated = true;
          });
          final langObj = SubtitleLanguageCatalog.findByCode(
            targetLanguage,
          );
          _showToastSubtitle(s.playerSubAutoTranslatedToast(langObj.name));
          return true;
        }
        return true;
      }
    } catch (e) {
      debugPrint('[PlayerScreen] Failed to auto-translate subtitle: $e');
    } finally {
      if (mounted) setState(() => _isAutoTranslating = false);
    }
    return false;
  }

  void _showToastSubtitle(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(Iconsax.subtitle, color: AppColors.primary, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        duration: const Duration(milliseconds: 2500),
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.surfaceVariant.withValues(alpha: 0.95),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.symmetric(horizontal: 40, vertical: 20),
      ),
    );
  }

  Future<void> _initializeStreaming() async {
    _hasAutoPlayedNext = false;
    _nextEpisodeButtonVisible = false;
    _nextEpisodeCountdownSecs = null;
    _autoPlayCancelledForCurrentEpisode = false;
    _hasTriggeredEndOfEpisodeSleep = false;

    // 0. OFFLINE LOCAL FILE PLAYBACK (Completely isolated from online streaming)
    if ((_currentLocalVideoPath != null &&
            _currentLocalVideoPath!.isNotEmpty) ||
        (widget.localVideoPath != null && widget.localVideoPath!.isNotEmpty)) {
      await _initOfflinePlayback();
      return;
    }

    // Auto-detect if title is already completed in offline downloads (offline playback without internet)
    if (widget.tmdbId != null && widget.tmdbId! > 0) {
      try {
        final existing = ref
            .read(downloadManagerProvider.notifier)
            .findExisting(
              mediaType: widget.mediaType ?? 'movie',
              tmdbId: widget.tmdbId!,
              season: widget.season,
              episode: widget.episode,
            );
        if (existing != null &&
            existing.isCompleted &&
            existing.videoPath.isNotEmpty) {
          final f = File(existing.videoPath);
          if (await f.exists() || await f.parent.exists()) {
            debugPrint(
              '[PlayerScreen] Auto-switching to offline download: ${existing.videoPath}',
            );
            _currentLocalVideoPath = existing.videoPath;
            _currentLocalSubtitlePath = existing.subtitlePath;
            await _initOfflinePlayback();
            return;
          }
        }
      } catch (e) {
        debugPrint('[PlayerScreen] Existing offline check note: $e');
      }
    }

    // 1. ONLINE STREAMING FLOW
    await _initOnlineStreaming();
  }

  /// Dedicated offline video player handler.
  /// Plays offline videos directly or via local loopback streaming with zero internet requirement.
  Future<void> _initOfflinePlayback() async {
    setState(() {
      _isLoading = true;
      _loadingStep = _PlayerLoadingStep.preparingOffline;
      _customLoadingStatus = null;
    });

    try {
      final s = ref.read(appStringsProvider);
      final rawPath = _currentLocalVideoPath ?? widget.localVideoPath!;
      final localFile = File(rawPath);
      debugPrint(
        '[PlayerScreen] Initializing offline playback: ${localFile.path}',
      );

      final mediaDir = localFile.parent;
      if (!await mediaDir.exists()) {
        if (mounted) {
          setState(() => _isLoading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(s.playerDownloadNotFound),
              backgroundColor: Colors.redAccent,
            ),
          );
          Navigator.of(context).pop();
        }
        return;
      }

      // 1. Auto-repair any legacy .cdat segments and playlists in mediaDir
      await VideoDownloadService.repairOfflineDirectoryIfNeeded(mediaDir);

      // 2. Discover the best offline playable file (MP4 -> HLS playlist -> TS fallback)
      final playable =
          await OfflineMp4Builder.findPlayableOfflineFile(mediaDir) ??
          localFile;

      _useNativePlayer = true;
      await _setupMpvOfflineOptions();

      final path = playable.path;
      final ext = path.split('.').last.toLowerCase();
      debugPrint('[PlayerScreen] Resolved offline playable: $path (ext: $ext)');

      bool attachedExternalOfflineAudio = false;
      if (ext == 'mp4' || ext == 'mkv') {
        // Direct standalone hardware container
        try {
          final mpv = (_player.platform as dynamic);
          await mpv?.setProperty('audio-files', '');
        } catch (_) {}
        final media = Media(path);
        await _player.open(media);
        unawaited(_syncPreviewMedia(media));
      } else if (ext == 'ts') {
        // Legacy unified MPEG-TS container (`video.ts`) with optional secondary `audio.ts`.
        // Always clear `audio-files` first and attach external `audio.ts` ONCE cleanly via
        // `AudioTrack.uri` (never double-loading via both `audio-files` and `audio-add`!).
        final secondaryAudio = await OfflineMp4Builder.getSecondaryAudioFile(
          mediaDir,
        );
        final hasSecondaryAudio =
            secondaryAudio != null && await secondaryAudio.exists();
        try {
          final mpv = (_player.platform as dynamic);
          await mpv?.setProperty('audio-files', '');
        } catch (_) {}

        final media = Media(path);
        await _player.open(media, play: !hasSecondaryAudio);
        unawaited(_syncPreviewMedia(media));

        if (hasSecondaryAudio) {
          try {
            await _player.setAudioTrack(
              AudioTrack.uri(secondaryAudio.path, title: 'Audio'),
            );
            attachedExternalOfflineAudio = true;
          } catch (_) {
            try {
              final mpv = (_player.platform as dynamic);
              await mpv?.command([
                'audio-add',
                secondaryAudio.path,
                'select',
                'Audio',
              ]);
              attachedExternalOfflineAudio = true;
            } catch (_) {}
          }
        }
      } else {
        // Offline HLS bundle (RFC 8216 #EXT-X-BYTERANGE over unified video.ts/audio.ts
        // OR legacy multi-segment bundle) served via LocalStreamServer (127.0.0.1 HTTP Range)
        try {
          final mpv = (_player.platform as dynamic);
          await mpv?.setProperty('audio-files', '');
        } catch (_) {}
        final masterFile = File('${mediaDir.path}/master.m3u8');
        final masterCineva = File('${mediaDir.path}/master.cineva');
        final videoM3u8File = File('${mediaDir.path}/video.m3u8');
        final hlsFile = (await masterFile.exists())
            ? masterFile
            : ((await masterCineva.exists())
                  ? masterCineva
                  : ((await videoM3u8File.exists()) ? videoM3u8File : null));

        if (hlsFile != null) {
          final port = await LocalStreamServer.instance.start();
          if (port > 0) {
            final fileName = hlsFile.path
                .split(RegExp(r'[\\/]'))
                .where((s) => s.isNotEmpty)
                .last;
            final cleanId = 'cineva_${mediaDir.path.hashCode.abs()}';
            final streamUrl = LocalStreamServer.instance.getStreamUrl(
              dirPath: mediaDir.path,
              fileName: fileName,
              id: cleanId,
            );
            debugPrint('[PlayerScreen] Opening local loopback HLS: $streamUrl');
            final media = Media(streamUrl);
            await _player.open(media);
            unawaited(_syncPreviewMedia(media));
          } else {
            final media = Media(path);
            await _player.open(media);
            unawaited(_syncPreviewMedia(media));
          }
        } else {
          // Fallback: direct media file
          final media = Media(path);
          await _player.open(media);
          unawaited(_syncPreviewMedia(media));
          final secondaryAudio = await OfflineMp4Builder.getSecondaryAudioFile(
            mediaDir,
          );
          if (secondaryAudio != null && await secondaryAudio.exists()) {
            try {
              await _player.setAudioTrack(
                AudioTrack.uri(secondaryAudio.path, title: 'Audio'),
              );
              attachedExternalOfflineAudio = true;
            } catch (_) {}
          }
        }
      }

      if (!attachedExternalOfflineAudio) {
        await _player.setAudioTrack(AudioTrack.auto());
      }
      await _player.setSubtitleTrack(SubtitleTrack.no());
      await _player.setVolume(_volume);
      await _player.play();
      _refreshEmbeddedAudioOptions();

      // Load offline subtitle if available
      var subPath = _currentLocalSubtitlePath ?? widget.localSubtitlePath;
      if (subPath == null || subPath.isEmpty) {
        try {
          final subFiles = mediaDir.listSync().whereType<File>().where(
            (f) => f.path.endsWith('.srt') || f.path.endsWith('.vtt'),
          );
          if (subFiles.isNotEmpty) {
            subPath = subFiles.first.path;
            _currentLocalSubtitlePath = subPath;
          }
        } catch (_) {}
      }

      if (subPath != null && subPath.isNotEmpty) {
        try {
          final subFile = File(subPath);
          if (await subFile.exists()) {
            final content = await subFile.readAsString();
            final cues = SubtitleCue.parseSrt(content);
            ref.read(activeSubtitleCuesProvider.notifier).state = cues;
            debugPrint(
              '[PlayerScreen] Loaded offline subtitle: ${cues.length} cues',
            );
            if (mounted) {
              setState(() {
                _streamSubtitles = [
                  SubtitleInfo(
                    id: 'offline_sub',
                    language: 'id',
                    languageName: 'Bahasa Indonesia (Offline)',
                    fileName: subPath!.split(RegExp(r'[\\/]')).last,
                    downloadCount: 1,
                    downloadUrl: subPath,
                  ),
                ];
                _selectedSubtitle = _streamSubtitles.first;
              });
            }
          }
        } catch (e) {
          debugPrint('[PlayerScreen] Failed to load offline subtitle: $e');
        }
      }

      if (mounted) {
        final s = ref.read(appStringsProvider);
        setState(() {
          _isLoading = false;
          _isBuffering = false;
          _currentQuality = 'Offline';
          _resolutionLabel = path.toLowerCase().endsWith('.mp4')
              ? s.tr('Lokal MP4', 'Local MP4', 'लोकल MP4')
              : 'Cineva Offline';
        });
      }
    } catch (e) {
      debugPrint('[PlayerScreen] Offline playback failed: $e');
      if (mounted) {
        final s = ref.read(appStringsProvider);
        setState(() => _isLoading = false);
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: AppColors.surfaceVariant,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Text(
              s.playerOfflineFailedTitle,
              style: GoogleFonts.plusJakartaSans(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
            content: Text(
              '${s.playerOfflineFailedDesc}\n\n$e',
              style: GoogleFonts.plusJakartaSans(
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
            actions: [
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/downloads');
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.black,
                ),
                child: Text(s.playerBackToDownloads),
              ),
            ],
          ),
        );
      }
    }
  }

  /// Online video streaming handler with Smart Stream multi-server engine.
  Future<void> _initOnlineStreaming() async {
    _dubbingScanGeneration++;
    setState(() {
      _isLoading = true;
      _streamNotFound = false;
      _loadingStep = _PlayerLoadingStep.connecting;
      _customLoadingStatus = null;
      _activeHlsAudioRenditions = const [];
      _embeddedAudioOptions = const [];
      _alternateDubbingOptions = const [];
      _activeDubbingOptionId = null;
      _isScanningDubbing = false;
      _hasScannedDubbing = false;
    });

    _currentTmdbId ??= widget.tmdbId;
    _currentImdbId ??= widget.imdbId;
    final isTv = _currentSeason != null && _currentEpisode != null;

    // 0. Resolve both TMDB and IMDb IDs from TMDB database so no media is blocked by missing IDs
    try {
      final resolved = await SmartStreamService.resolveIds(
        tmdbId: _currentTmdbId,
        imdbId: _currentImdbId,
        isTv: isTv,
      );
      if (resolved.tmdbId > 0) {
        _currentTmdbId = resolved.tmdbId;
      }
      if (resolved.imdbId != null && resolved.imdbId!.isNotEmpty) {
        _currentImdbId = resolved.imdbId;
      }
    } catch (e) {
      debugPrint('[PlayerScreen] resolveIds exception: $e');
    }

    if (_currentTmdbId != null && _currentTmdbId! > 0) {
      unawaited(
        SmartStreamService.fetchOriginalLanguage(
          tmdbId: _currentTmdbId!,
          isTv: isTv,
        ).then((origLang) {
          if (mounted && origLang != null && origLang.isNotEmpty) {
            _originalLanguage = origLang;
            _refreshEmbeddedAudioOptions();
          }
        }),
      );
    }

    if (_currentTmdbId == null || _currentTmdbId == 0) {
      debugPrint('[PlayerScreen] Unable to resolve TMDB ID');
      if (mounted) {
        setState(() {
          _customLoadingStatus = null;
          _isLoading = false;
          _streamNotFound = true;
        });
      }
      return;
    }

    final loader = ref.read(providerLoaderServiceProvider);
    try {
      final providers = await loader.getAvailableProviders();
      final combined = SmartStreamService.buildCombinedServers(providers);
      final currentProv = _currentServer.videoProvider;
      final currentIsDisabled = currentProv != null &&
          ProviderControlService.current.isDisabled(
            currentProv.apiId ?? currentProv.codeName,
          );
      if (mounted) {
        setState(() {
          _availableServers = combined;
          if ((!_isManualServerSelection || currentIsDisabled) &&
              combined.isNotEmpty) {
            _currentServer = combined.first;
          }
        });
      }
    } catch (_) {}

    if (_currentServer.isDirectHls) {
      ProviderSelection? selection;

      if (_isManualServerSelection && _currentServer.videoProvider != null) {
        if (mounted) {
          final s = ref.read(appStringsProvider);
          setState(() {
            _customLoadingStatus = s.playerTryingServer(
              _currentServer.videoProvider!.displayName,
            );
          });
        }
        try {
          final res = await loader.loadFromProvider(
            provider: _currentServer.videoProvider!,
            tmdbId: _currentTmdbId!,
            season: _currentSeason,
            episode: _currentEpisode,
          );
          if (res.hasPlayableStreams) {
            selection = ProviderSelection(
              provider: _currentServer.videoProvider!,
              result: res,
            );
          }
        } catch (e) {
          debugPrint('[PlayerScreen] Error loading from selected provider: $e');
        }
      }

      // 2. If not specifically picked or selected provider failed, run the failover loader
      selection ??= await loader.loadFirstSuccessful(
        tmdbId: _currentTmdbId!,
        season: _currentSeason,
        episode: _currentEpisode,
        onStartAttempt: (provider) {
          if (mounted) {
            final s = ref.read(appStringsProvider);
            setState(() {
              _customLoadingStatus = s.playerTryingServer(provider.displayName);
            });
          }
        },
        onProgress: (provider, isSuccess, error) {
          if (mounted && isSuccess) {
            setState(() {
              _customLoadingStatus = null;
            });
          }
        },
      );

      if (selection != null && selection.result.hasPlayableStreams) {
        if (mounted) {
          setState(() {
            _customLoadingStatus = null;
          });
        }
        final links = selection.result.videoLinks!;
        final defaultQuality = SettingsService.getDefaultQuality();
        final targetQuality =
            _currentQuality.isNotEmpty && _currentQuality != 'Offline'
            ? _currentQuality
            : defaultQuality;

        // Prefer Master HLS playlist (Auto / carries #EXT-X-MEDIA:TYPE=AUDIO) so libmpv
        // preserves all alternate audio tracks; target resolution is then applied via
        // `_selectQualityTrack(targetQuality)` without stripping audio renditions.
        RegularVideoLinks bestLink = links.first;
        final masterHlsLink = links.where((l) {
          final url = l.url ?? '';
          final q = (l.quality ?? '').toLowerCase();
          final isHls = l.isM3U8 == true || url.toLowerCase().contains('.m3u8');
          return url.isNotEmpty &&
              isHls &&
              (q == 'auto' || l.hlsAudioRenditions.isNotEmpty);
        }).firstOrNull;

        if (masterHlsLink != null) {
          bestLink = masterHlsLink;
        } else if (targetQuality != 'Auto' && links.length > 1) {
          final targetH =
              int.tryParse(targetQuality.replaceAll(RegExp(r'[^0-9]'), '')) ??
              1080;
          final match = links.where((l) {
            final q = (l.quality ?? '').toLowerCase();
            return q.contains('${targetH}p') || q.contains('$targetH');
          }).firstOrNull;
          if (match != null && match.url != null && match.url!.isNotEmpty) {
            bestLink = match;
          }
        }

        final streamUrl = bestLink.url!;
        final streamHeaders =
            bestLink.headers ??
            (selection.provider.type == VideoProviderType.directVixSrc
                ? VixSrcStreamService.headers
                : null);

        _activeVideoProvider = selection.provider;
        _activeStreamUrl = streamUrl;
        _activeStreamHeaders = streamHeaders;
        _activeProviderLinks = links;
        _activeHlsAudioRenditions = bestLink.hlsAudioRenditions;

        debugPrint(
          '[PlayerScreen] Playing native Master stream from ${selection.provider.displayName}: $streamUrl',
        );
        _useNativePlayer = true;
        _currentServer = SmartStreamServer.fromVideoProvider(
          selection.provider,
        );

        // Map provider subtitles into Cineva subtitle overlay
        if (selection.result.subtitleLinks != null &&
            selection.result.subtitleLinks!.isNotEmpty) {
          _streamSubtitles = selection.result.subtitleLinks!
              .map((sub) => sub.toSubtitleInfo())
              .toList();
        } else {
          _streamSubtitles = [];
        }

        if (mounted) {
          setState(() {
            _loadingStep = _PlayerLoadingStep.preparingBuffer;
          });
        }

        // Apply fast initial buffer + 3-minute background cache before stream open
        await _setupMpvFastBufferOptions();

        // Opening the stream with headers ensures full CDN & audio rendition is bound
        final media = Media(streamUrl, httpHeaders: streamHeaders);
        await _player.open(media);
        unawaited(_syncPreviewMedia(media));
        // CRITICAL: Disable mpv's internal subtitles so they do not bypass Cineva's settings!
        await _player.setSubtitleTrack(SubtitleTrack.no());
        await _player.setVolume(_volume);

        _hasAppliedDefaultQuality = false;

        if (mounted) {
          setState(() {
            _isLoading = false;
            _currentQuality = targetQuality;
            _resolutionLabel = _formatResolutionLabel(targetQuality);
          });
        }

        if (_player.state.tracks.video.isNotEmpty) {
          _hasAppliedDefaultQuality = true;
          if (targetQuality != 'Auto') {
            unawaited(_selectQualityTrack(targetQuality));
          }
        }

        _refreshEmbeddedAudioOptions();

        // Subtitles and dubbed audio discovery run asynchronously in background
        // so video playback begins immediately on original audio!
        unawaited(_loadSubtitles());
        unawaited(_discoverAudioDubbing());
        return;
      }

      // If all Direct HLS providers fail, do NOT auto-failover to web server!
      // Unreleased, theatrical, or unavailable movies do not exist on external web servers either,
      // and auto-switching causes ad clips or unrelated fallback movies to be played instead.
      debugPrint(
        '[PlayerScreen] All direct HLS streams unavailable for tmdbId=$_currentTmdbId. Showing Stream Not Available state.',
      );
      if (mounted) {
        setState(() {
          _customLoadingStatus = null;
          _isLoading = false;
          _streamNotFound = true;
        });
      }
      return;
    }

    // Load web streaming server (when user explicitly selected a web fallback server)
    await _loadWebServer(_currentServer);
  }

  // ── Audio & Dubbing Discovery & Selection ──

  void _refreshEmbeddedAudioOptions() {
    if (!mounted) return;
    final discovery = ref.read(audioDubbingDiscoveryServiceProvider);
    final appLang = ref.read(appLanguageProvider).code;
    final options = discovery.buildEmbeddedAudioOptions(
      rawMediaKitTracks: _player.state.tracks.audio,
      activeHlsRenditions: _activeHlsAudioRenditions,
      originalLanguage: _originalLanguage,
      appLanguageCode: appLang,
    );
    setState(() {
      _embeddedAudioOptions = options;
    });
  }

  Future<void> _discoverAudioDubbing({bool forceRescan = false}) async {
    final isOffline =
        (_currentLocalVideoPath != null &&
            _currentLocalVideoPath!.isNotEmpty) ||
        (widget.localVideoPath != null && widget.localVideoPath!.isNotEmpty);
    if (isOffline || !_useNativePlayer) return;
    if (_isScanningDubbing && !forceRescan) return;

    final tmdbId = _currentTmdbId ?? widget.tmdbId ?? 0;
    if (tmdbId <= 0) return;

    final generation = ++_dubbingScanGeneration;
    if (mounted) {
      setState(() {
        _isScanningDubbing = true;
      });
    }

    try {
      final isTv = _currentSeason != null && _currentEpisode != null;
      _originalLanguage ??= await SmartStreamService.fetchOriginalLanguage(
        tmdbId: tmdbId,
        isTv: isTv,
      );
      if (!mounted || generation != _dubbingScanGeneration) return;

      final discovery = ref.read(audioDubbingDiscoveryServiceProvider);
      final appLang = ref.read(appLanguageProvider).code;
      final result = await discovery.discoverDubbing(
        tmdbId: tmdbId,
        season: _currentSeason,
        episode: _currentEpisode,
        originalLanguage: _originalLanguage,
        appLanguageCode: appLang,
        activeProvider: _activeVideoProvider,
        activeStreamUrl: _activeStreamUrl,
        activeStreamHeaders: _activeStreamHeaders,
        activeProviderLinks: _activeProviderLinks,
        knownActiveRenditions: _activeHlsAudioRenditions,
        isCancelled: () => !mounted || generation != _dubbingScanGeneration,
      );

      if (!mounted || generation != _dubbingScanGeneration) return;

      _activeHlsAudioRenditions = result.activeStreamHlsRenditions;
      final embedded = discovery.buildEmbeddedAudioOptions(
        rawMediaKitTracks: _player.state.tracks.audio,
        activeHlsRenditions: _activeHlsAudioRenditions,
        originalLanguage: _originalLanguage,
        appLanguageCode: appLang,
      );

      setState(() {
        _embeddedAudioOptions = embedded;
        _alternateDubbingOptions = result.alternateDubbingSources;
        _isScanningDubbing = false;
        _hasScannedDubbing = true;
      });
    } catch (e) {
      debugPrint('[PlayerScreen] Dubbing discovery error: $e');
      if (mounted && generation == _dubbingScanGeneration) {
        setState(() {
          _isScanningDubbing = false;
          _hasScannedDubbing = true;
        });
      }
    }
  }

  bool _isAudioOptionActive(DiscoveredAudioOption option) {
    if (option.sourceType == AudioTrackSourceType.dubbedProviderStream) {
      return _activeDubbingOptionId == option.id;
    }
    if (option.embeddedTrack != null) {
      final activeTrack = _player.state.track.audio;
      if (activeTrack.id == option.embeddedTrack!.id) {
        return true;
      }
      // When libmpv is on 'auto', the first real track is typically active
      if (activeTrack.id == 'auto' &&
          _embeddedAudioOptions.isNotEmpty &&
          _embeddedAudioOptions.first.id == option.id) {
        return true;
      }
      return false;
    }
    return _activeDubbingOptionId == option.id;
  }

  String _activeAudioSummary(AppStrings s) {
    final totalOptions =
        _embeddedAudioOptions.length + _alternateDubbingOptions.length;
    if (totalOptions <= 1) return '';

    DiscoveredAudioOption? active;
    for (final opt in [
      ..._embeddedAudioOptions,
      ..._alternateDubbingOptions,
    ]) {
      if (_isAudioOptionActive(opt)) {
        active = opt;
        break;
      }
    }

    if (active != null) {
      return active.localizedLabel(s);
    }
    return s.playerAudioLanguagesCount(totalOptions);
  }

  Future<void> _selectAudioOption(DiscoveredAudioOption option) async {
    final s = ref.read(appStringsProvider);
    final label = option.localizedLabel(s);

    // 1. Instant switch for embedded track on the active stream
    if (option.sourceType == AudioTrackSourceType.embedded &&
        option.embeddedTrack != null) {
      try {
        await _player.setAudioTrack(option.embeddedTrack!);
        if (mounted) {
          setState(() {
            _activeDubbingOptionId = null;
          });
          _showToastSubtitle(s.playerAudioSwitchedToast(label));
        }
      } catch (e) {
        debugPrint('[PlayerScreen] setAudioTrack error: $e');
      }
      return;
    }

    // 2. External HLS audio rendition on the active master stream
    if (option.sourceType == AudioTrackSourceType.hlsRendition &&
        option.hlsRendition?.uri != null &&
        option.hlsRendition!.uri!.isNotEmpty) {
      try {
        // First check if libmpv already exposed a matching embedded track
        final realTracks = AudioLanguageHelper.filterRealAudioTracks(
          _player.state.tracks.audio,
        );
        final matchTrack = realTracks.where((t) {
          final norm = AudioLanguageHelper.normalizeLanguageCode(
            t.language ?? t.title,
          );
          return option.languageCode != 'unknown' &&
              norm == option.languageCode;
        }).firstOrNull;

        if (matchTrack != null) {
          await _player.setAudioTrack(matchTrack);
        } else {
          final mpv = (_player.platform as dynamic);
          await mpv?.command([
            'audio-add',
            option.hlsRendition!.uri!,
            'select',
            option.rawLabel,
          ]);
        }

        if (mounted) {
          setState(() {
            _activeDubbingOptionId = option.id;
          });
          _refreshEmbeddedAudioOptions();
          _showToastSubtitle(s.playerAudioSwitchedToast(label));
        }
      } catch (e) {
        debugPrint('[PlayerScreen] Failed to attach HLS audio rendition: $e');
        if (mounted) {
          _showToastSubtitle(s.playerAudioSwitchFailed);
        }
      }
      return;
    }

    // 3. Seamless switch to an alternate dubbed provider stream while preserving playback timestamp
    if (option.sourceType == AudioTrackSourceType.dubbedProviderStream &&
        option.streamLink?.url != null &&
        option.streamLink!.url!.isNotEmpty) {
      if (_isSwitchingAudioStream) return;

      final savedPos = _position;
      final wasPlaying = _isPlaying;
      final prevUrl = _activeStreamUrl;
      final prevHeaders = _activeStreamHeaders;
      final prevProvider = _activeVideoProvider;
      final prevServer = _currentServer;
      final prevDubbingId = _activeDubbingOptionId;

      setState(() {
        _isSwitchingAudioStream = true;
      });
      _showToastSubtitle(s.playerAudioSwitchingDubStream(label));

      try {
        final targetUrl = option.streamLink!.url!;
        final targetHeaders =
            option.streamLink!.headers ??
            (option.provider?.type == VideoProviderType.directVixSrc
                ? VixSrcStreamService.headers
                : null);

        await _setupMpvFastBufferOptions();
        final media = Media(targetUrl, httpHeaders: targetHeaders);
        await _player.open(media, play: wasPlaying);
        unawaited(_syncPreviewMedia(media));
        await _player.setSubtitleTrack(SubtitleTrack.no());
        await _player.setVolume(_volume);
        await _player.setRate(_playbackSpeed);

        if (savedPos > const Duration(seconds: 1)) {
          await Future.delayed(const Duration(milliseconds: 250));
          await _player.seek(savedPos);
        }
        if (wasPlaying) {
          await _player.play();
        }

        if (!mounted) return;
        _activeStreamUrl = targetUrl;
        _activeStreamHeaders = targetHeaders;
        if (option.provider != null) {
          _activeVideoProvider = option.provider;
          _currentServer = SmartStreamServer.fromVideoProvider(
            option.provider!,
          );
        }
        _activeHlsAudioRenditions = option.streamLink!.hlsAudioRenditions;

        // If the newly opened dubbed stream has multiple embedded tracks and one matches
        // the selected dubbing language, select that track automatically.
        if (option.languageCode != 'unknown' &&
            option.languageCode != 'multi') {
          await Future.delayed(const Duration(milliseconds: 300));
          if (mounted) {
            final realTracks = AudioLanguageHelper.filterRealAudioTracks(
              _player.state.tracks.audio,
            );
            final targetTrack = realTracks.where((t) {
              final norm = AudioLanguageHelper.normalizeLanguageCode(
                t.language ?? t.title,
              );
              return norm == option.languageCode;
            }).firstOrNull;
            if (targetTrack != null) {
              await _player.setAudioTrack(targetTrack);
            }
          }
        }

        if (mounted) {
          setState(() {
            _activeDubbingOptionId = option.id;
            _isSwitchingAudioStream = false;
          });
          _refreshEmbeddedAudioOptions();
          _showToastSubtitle(s.playerAudioSwitchedToast(label));
        }
      } catch (e) {
        debugPrint('[PlayerScreen] Failed to switch to dubbed stream: $e');
        // Roll back safely to the previous stream if dubbed stream fails
        if (prevUrl != null && prevUrl.isNotEmpty) {
          try {
            final media = Media(prevUrl, httpHeaders: prevHeaders);
            await _player.open(media, play: wasPlaying);
            unawaited(_syncPreviewMedia(media));
            await _player.setSubtitleTrack(SubtitleTrack.no());
            await _player.setVolume(_volume);
            await _player.setRate(_playbackSpeed);
            if (savedPos > const Duration(seconds: 1)) {
              await Future.delayed(const Duration(milliseconds: 250));
              await _player.seek(savedPos);
            }
          } catch (_) {}
        }
        if (mounted) {
          setState(() {
            _activeStreamUrl = prevUrl;
            _activeStreamHeaders = prevHeaders;
            _activeVideoProvider = prevProvider;
            _currentServer = prevServer;
            _activeDubbingOptionId = prevDubbingId;
            _isSwitchingAudioStream = false;
          });
          _showToastSubtitle(s.playerAudioSwitchFailed);
        }
      }
    }
  }

  Future<void> _loadWebServer(SmartStreamServer server) async {
    _useNativePlayer = false;
    _isWebPlaying = true;
    _isPlaying = true;

    // Mute and stop native player before fallback
    try {
      await _player.setVolume(0.0);
      await _player.pause();
      await _player.stop();
    } catch (_) {}

    final streamUrl = server.buildUrl(
      tmdbId: _currentTmdbId ?? 0,
      imdbId: _currentImdbId,
      season: _currentSeason,
      episode: _currentEpisode,
    );

    debugPrint(
      '[PlayerScreen] Loading web stream from ${server.name}: $streamUrl',
    );

    if (!kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
      debugPrint('[PlayerScreen] WebView fallback not supported on desktop platform');
      if (mounted) {
        final s = ref.read(appStringsProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.tr(
                'Server webview tidak didukung di platform desktop',
                'WebView server is not supported on desktop platform',
                'डेस्कटॉप प्लेटफ़ॉर्म पर वेबव्यू सर्वर समर्थित नहीं है',
              ),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    final controller = WebViewController();
    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..addJavaScriptChannel(
        'CinevaStreamBridge',
        onMessageReceived: (JavaScriptMessage message) {
          _handleBridgeMessage(message.message);
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (url) {
            if (mounted) {
              setState(() => _loadingStep = _PlayerLoadingStep.preparingBackup);
            }
          },
          onProgress: (progress) async {
            if (progress >= 25) {
              try {
                await controller.runJavaScript(
                  "if (!document.getElementById('cineva-cleaner-style')) {"
                  "  const style = document.createElement('style');"
                  "  style.id = 'cineva-cleaner-style';"
                  "  style.innerHTML = `${SmartStreamService.cinemaCleanerCss.replaceAll('`', r'\`')}`;"
                  "  (document.head || document.documentElement).appendChild(style);"
                  "}",
                );
              } catch (_) {}
            }
          },
          onPageFinished: (url) async {
            try {
              // 1. Inject cinema ad-cleaner CSS to hide external web ads & intrusive overlays
              await controller.runJavaScript(
                "if (!document.getElementById('cineva-cleaner-style')) {"
                "  const style = document.createElement('style');"
                "  style.id = 'cineva-cleaner-style';"
                "  style.innerHTML = `${SmartStreamService.cinemaCleanerCss.replaceAll('`', r'\`')}`;"
                "  (document.head || document.documentElement).appendChild(style);"
                "}",
              );
              // 2. Inject stream sniffer JS to detect .m3u8 / .mp4 video stream URLs
              await controller.runJavaScript(
                SmartStreamService.streamSnifferJs,
              );
            } catch (_) {}
            if (mounted) setState(() => _isLoading = false);
          },
          onNavigationRequest: (request) {
            final url = request.url.toLowerCase();
            if (url.startsWith('intent://') ||
                url.startsWith('market://') ||
                url.startsWith('vnd.youtube:') ||
                url.contains('play.google.com') ||
                url.contains('shopee') ||
                url.contains('lazada') ||
                url.contains('tokopedia') ||
                url.contains('casino') ||
                url.contains('betting') ||
                url.contains('slot') ||
                url.contains('judi') ||
                url.contains('adclick') ||
                url.contains('popads') ||
                url.contains('adsterra') ||
                url.contains('doubleclick') ||
                url.contains('googleads') ||
                url.contains('onclick') ||
                url.contains('banner')) {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      );

    await controller.loadRequest(Uri.parse(streamUrl));

    if (mounted) {
      setState(() {
        _webViewController = controller;
        // Keep _isLoading = true until onPageFinished or stream playback begins,
        // preventing double controls from colliding on initial webview load.
      });
      unawaited(_loadSubtitles());
    }

    // Safety fallback: ensure loading overlay does not hang if onPageFinished is delayed
    Future.delayed(const Duration(seconds: 6), () {
      if (mounted && _isLoading && _webViewController == controller) {
        setState(() => _isLoading = false);
      }
    });
  }

  void _handleBridgeMessage(String rawJson) {
    try {
      final data = jsonDecode(rawJson) as Map<String, dynamic>;
      final type = data['type'] as String?;
      if (type == 'STREAM_FOUND') {
        final directUrl = data['url'] as String?;
        if (directUrl != null &&
            directUrl.isNotEmpty &&
            !directUrl.startsWith('blob:') &&
            !SmartStreamService.isAdUrl(directUrl)) {
          _upgradeToNativePlayer(directUrl);
        }
      } else if (type == 'TIME_UPDATE') {
        final timeMs = data['timeMs'] as int?;
        if (timeMs != null && !_useNativePlayer && mounted) {
          final pos = Duration(milliseconds: timeMs);
          _position = pos;
          _positionNotifier.value = pos;
          if (_isLoading && timeMs > 500) {
            setState(() => _isLoading = false);
          }
        }
      } else if (type == 'DURATION_UPDATE') {
        final durationMs = data['durationMs'] as int?;
        if (durationMs != null &&
            durationMs > 0 &&
            !_useNativePlayer &&
            mounted) {
          setState(() {
            _duration = Duration(milliseconds: durationMs);
          });
        }
      } else if (type == 'PLAY_STATE') {
        final playing = data['playing'] as bool?;
        if (playing != null && !_useNativePlayer && mounted) {
          setState(() {
            _isPlaying = playing;
            _isWebPlaying = playing;
            if (playing && _isLoading) {
              _isLoading = false;
            }
          });
        }
      } else if (type == 'BUFFERING_STATE') {
        final buffering = data['buffering'] as bool?;
        if (buffering != null && !_useNativePlayer && mounted) {
          setState(() {
            _isBuffering = buffering;
          });
        }
      }
    } catch (e) {
      debugPrint('[PlayerScreen] Bridge message parse error: $e');
    }
  }

  Future<void> _upgradeToNativePlayer(String directStreamUrl) async {
    if (_useNativePlayer) return;
    if (SmartStreamService.isAdUrl(directStreamUrl)) {
      debugPrint('[PlayerScreen] Ignored ad stream URL: $directStreamUrl');
      return;
    }
    debugPrint(
      '[PlayerScreen] Sniffed direct stream URL! Upgrading to native player: $directStreamUrl',
    );
    try {
      // Pause & clear webview
      await _webViewController?.runJavaScript(
        'var v = document.querySelector("video"); if (v) { v.pause(); v.src = ""; v.load(); }',
      );
      await _setupMpvFastBufferOptions();
      final media = Media(directStreamUrl);
      await _player.open(media);
      unawaited(_syncPreviewMedia(media));
      await _player.setSubtitleTrack(SubtitleTrack.no());
      await _player.setVolume(_volume);

      final defaultQuality = SettingsService.getDefaultQuality();
      final targetQuality =
          _currentQuality.isNotEmpty && _currentQuality != 'Offline'
          ? _currentQuality
          : defaultQuality;
      _hasAppliedDefaultQuality = false;

      if (mounted) {
        setState(() {
          _useNativePlayer = true;
          _isLoading = false;
          _currentQuality = targetQuality;
          _resolutionLabel = _formatResolutionLabel(targetQuality);
        });
      }

      if (_player.state.tracks.video.isNotEmpty) {
        _hasAppliedDefaultQuality = true;
        if (targetQuality != 'Auto') {
          unawaited(_selectQualityTrack(targetQuality));
        }
      }
      unawaited(_loadSubtitles());
    } catch (e) {
      debugPrint('[PlayerScreen] Failed to upgrade sniffed stream: $e');
    }
  }

  Future<void> _switchServer(SmartStreamServer server) async {
    if (_currentServer.id == server.id && !_isLoading) {
      setState(() {
        _activePopup = _PlayerMiniPopup.none;
      });
      return;
    }

    setState(() {
      _isManualServerSelection = true;
      _currentServer = server;
      _activePopup = _PlayerMiniPopup.none;
      _isLoading = true;
      _streamNotFound = false;
      _loadingStep = _PlayerLoadingStep.connecting;
      _customLoadingStatus = ref
          .read(appStringsProvider)
          .playerServerSwitched(server.name);
      _hasAppliedDefaultQuality = false;
    });

    try {
      await _player.pause();
      await _player.stop();
    } catch (_) {}

    try {
      await _webViewController?.runJavaScript(
        'var v = document.querySelector("video"); if (v) { v.pause(); v.src = ""; v.load(); }',
      );
      await _webViewController?.loadRequest(Uri.parse('about:blank'));
      _webViewController = null;
    } catch (_) {}

    if (server.isDirectHls) {
      await _initOnlineStreaming();
    } else {
      await _loadWebServer(server);
    }
  }

  // ── Quality Switching ──

  Future<void> _selectQualityTrack(String quality) async {
    final videoTracks = _player.state.tracks.video;
    if (videoTracks.length <= 1) return;

    VideoTrack targetTrack;
    if (quality == 'Auto') {
      targetTrack = VideoTrack.auto();
    } else {
      final targetH =
          int.tryParse(quality.replaceAll(RegExp(r'[^0-9]'), '')) ?? 1080;
      VideoTrack? matched = videoTracks
          .where((t) => (t.h ?? 0) == targetH)
          .firstOrNull;
      if (matched == null) {
        final sorted = List<VideoTrack>.from(videoTracks)
          ..sort((a, b) => (a.h ?? 0).compareTo(b.h ?? 0));
        matched =
            sorted.where((t) => (t.h ?? 0) <= targetH).lastOrNull ??
            sorted.first;
      }
      targetTrack = matched;
    }

    if (_player.state.track.video.id != targetTrack.id) {
      final savedPos = _position;
      final wasPlaying = _isPlaying;
      debugPrint(
        '[PlayerScreen] Applying quality track: ${targetTrack.id} ($quality)',
      );
      try {
        await _player.setVideoTrack(targetTrack);
        if (savedPos > const Duration(seconds: 1)) {
          await Future.delayed(const Duration(milliseconds: 150));
          await _player.seek(savedPos);
          if (wasPlaying) {
            await _player.play();
          }
        }
      } catch (e) {
        debugPrint('[PlayerScreen] Failed to apply quality track: $e');
      }
    }
  }

  Future<void> _setQuality(String quality) async {
    if (_currentQuality == quality) {
      setState(() => _activePopup = _PlayerMiniPopup.none);
      return;
    }

    final savedPos = _position;
    final wasPlaying = _isPlaying;

    setState(() {
      _currentQuality = quality;
      _resolutionLabel = _formatResolutionLabel(quality);
      _activePopup = _PlayerMiniPopup.none;
    });

    final videoTracks = _player.state.tracks.video;
    if (videoTracks.length > 1) {
      VideoTrack targetTrack;
      if (quality == 'Auto') {
        targetTrack = VideoTrack.auto();
      } else {
        final targetH =
            int.tryParse(quality.replaceAll(RegExp(r'[^0-9]'), '')) ?? 1080;
        VideoTrack? matched = videoTracks
            .where((t) => (t.h ?? 0) == targetH)
            .firstOrNull;
        if (matched == null) {
          final sorted = List<VideoTrack>.from(videoTracks)
            ..sort((a, b) => (a.h ?? 0).compareTo(b.h ?? 0));
          matched =
              sorted.where((t) => (t.h ?? 0) <= targetH).lastOrNull ??
              sorted.first;
        }
        targetTrack = matched;
      }

      if (_player.state.track.video.id != targetTrack.id) {
        _isSwitchingQuality = true;
        _qualityRestorePos = savedPos;

        try {
          await _player.setVideoTrack(targetTrack);

          if (savedPos > const Duration(seconds: 1)) {
            // Give mpv demuxer a moment to switch variant playlist before seeking
            await Future.delayed(const Duration(milliseconds: 150));
            await _player.seek(savedPos);
            if (wasPlaying) {
              await _player.play();
            }

            // Safety double-check after 250ms to ensure position didn't stick to 0
            await Future.delayed(const Duration(milliseconds: 250));
            if (_player.state.position.inSeconds < 1 &&
                savedPos.inSeconds > 2) {
              await _player.seek(savedPos);
              if (wasPlaying) {
                await _player.play();
              }
            }
          }
        } catch (e) {
          debugPrint('[PlayerScreen] Quality switch error: $e');
        } finally {
          // Release lock after small grace period
          Future.delayed(const Duration(milliseconds: 500), () {
            if (mounted) {
              _isSwitchingQuality = false;
              _qualityRestorePos = null;
            }
          });
        }
      }
    }
    _resetControlsTimer();
  }

  // ── Volume & Audio Boost ──

  void _setVolume(double newVolume) {
    final clamped = newVolume.clamp(0.0, 150.0);
    if (clamped > 0.0) {
      _preMuteVolume = clamped;
    }
    setState(() {
      _volume = clamped;
      _showVolumeIndicator = true;
    });
    _player.setVolume(clamped);

    _volumeIndicatorTimer?.cancel();
    _volumeIndicatorTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _showVolumeIndicator = false);
    });
  }

  void _toggleMute() {
    if (_volume > 0.0) {
      _preMuteVolume = _volume;
      _setVolume(0.0);
    } else {
      _setVolume(_preMuteVolume > 0.0 ? _preMuteVolume : 100.0);
    }
  }

  // ── Screen Brightness Gesture Control ──

  void _setBrightness(double newBrightness) {
    final clamped = newBrightness.clamp(0.05, 1.0);
    setState(() {
      _brightness = clamped;
      _showBrightnessIndicator = true;
    });

    try {
      _brightnessChannel.invokeMethod('setBrightness', {'brightness': clamped});
    } catch (_) {}

    _brightnessIndicatorTimer?.cancel();
    _brightnessIndicatorTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _showBrightnessIndicator = false);
    });
  }

  void _resetBrightness() {
    try {
      _brightnessChannel.invokeMethod('resetBrightness');
    } catch (_) {}
  }

  // ── Unified Custom Controls ──

  void _togglePlayPause({bool showHudFeedback = false}) {
    _resetControlsTimer();
    final wp = ref.read(watchPartyProvider);
    if (wp.isInRoom && !wp.canControlVideo) {
      final s = ref.read(appStringsProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.watchPartyHostOnlyControlNotice),
          backgroundColor: Colors.amber[900],
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    final willPause = _isPlaying;

    if (_useNativePlayer) {
      _player.playOrPause();
    } else {
      _webViewController?.runJavaScript(
        'var v = document.querySelector("video"); if (v) { if (v.paused) { v.play(); } else { v.pause(); } }',
      );
      setState(() {
        _isWebPlaying = !_isWebPlaying;
        _isPlaying = _isWebPlaying;
      });
    }

    if (showHudFeedback) {
      _triggerDoubleTapHud(
        zone: PlayerDoubleTapZone.center,
        isPausedFeedback: willPause,
      );
    }

    if (wp.isInRoom && wp.canControlVideo) {
      final nextPlaying = !willPause;
      ref.read(watchPartyProvider.notifier).updatePlayback(
            isPlaying: nextPlaying,
            positionSeconds: _position.inMilliseconds / 1000.0,
            action: nextPlaying ? 'play' : 'pause',
          );
    }
  }

  void _seekRelative(int seconds, {bool showHudFeedback = false}) {
    _resetControlsTimer();
    final wp = ref.read(watchPartyProvider);
    if (wp.isInRoom && !wp.canControlVideo) {
      final s = ref.read(appStringsProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.watchPartyHostOnlyControlNotice),
          backgroundColor: Colors.amber[900],
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    final target = _position + Duration(seconds: seconds);
    final clamped = target < Duration.zero ? Duration.zero : target;
    _position = clamped;
    _positionNotifier.value = clamped;
    if (_useNativePlayer) {
      _player.seek(clamped);
    } else {
      _webViewController?.runJavaScript(
        'var v = document.querySelector("video"); if (v) { v.currentTime = Math.max(0, v.currentTime + $seconds); }',
      );
    }

    if (showHudFeedback) {
      _triggerDoubleTapHud(
        zone: seconds < 0
            ? PlayerDoubleTapZone.left
            : PlayerDoubleTapZone.right,
        seekDeltaSeconds: seconds,
      );
    }

    if (wp.isInRoom && wp.canControlVideo) {
      ref.read(watchPartyProvider.notifier).updatePlayback(
            isPlaying: _isPlaying,
            positionSeconds: clamped.inMilliseconds / 1000.0,
            action: seconds > 0 ? 'forward' : 'rewind',
          );
    }
  }

  void _triggerDoubleTapHud({
    required PlayerDoubleTapZone zone,
    int seekDeltaSeconds = 0,
    bool isPausedFeedback = false,
  }) {
    _doubleTapFeedbackTimer?.cancel();
    final isSameSeekDirection =
        _activeDoubleTapZone == zone && zone != PlayerDoubleTapZone.center;
    final nextAccumulated = zone == PlayerDoubleTapZone.center
        ? 0
        : (isSameSeekDirection
              ? _accumulatedSeekSeconds + seekDeltaSeconds.abs()
              : seekDeltaSeconds.abs());

    setState(() {
      _activeDoubleTapZone = zone;
      _accumulatedSeekSeconds = nextAccumulated;
      _lastDoubleTapPausedState = isPausedFeedback;
      _doubleTapFeedbackNonce++;
    });

    _doubleTapFeedbackTimer = Timer(const Duration(milliseconds: 780), () {
      if (!mounted) return;
      setState(() {
        _activeDoubleTapZone = null;
        _accumulatedSeekSeconds = 0;
      });
    });
  }

  void _handlePlayerVerticalDrag(DragUpdateDetails details, double videoWidth) {
    if (_isScreenLocked || _showGestureTutorial) return;
    final primaryDelta = details.primaryDelta;
    if (primaryDelta == null) return;
    if (details.localPosition.dx > videoWidth / 2) {
      final delta = -primaryDelta * 0.5;
      _setVolume(_volume + delta);
    } else {
      final delta = -primaryDelta / 250.0;
      _setBrightness(_brightness + delta);
    }
  }

  void _handleThreeZoneDoubleTap(double totalWidth) {
    if (_isScreenLocked ||
        _isLoading ||
        _streamNotFound ||
        _showGestureTutorial) {
      return;
    }
    final localDx = _lastDoubleTapLocalX ?? (totalWidth / 2);
    final zone = resolvePlayerDoubleTapZone(
      localDx: localDx,
      totalWidth: totalWidth,
    );
    switch (zone) {
      case PlayerDoubleTapZone.left:
        _seekRelative(-10, showHudFeedback: true);
        break;
      case PlayerDoubleTapZone.center:
        if (!_isBuffering) {
          _togglePlayPause(showHudFeedback: true);
        }
        break;
      case PlayerDoubleTapZone.right:
        _seekRelative(10, showHudFeedback: true);
        break;
    }
  }

  void _maybeShowFirstTimeGestureTutorial() {
    if (!mounted ||
        _isLoading ||
        _streamNotFound ||
        _isInNativePip ||
        _isScreenLocked ||
        _showGestureTutorial) {
      return;
    }
    if (SettingsService.hasSeenPlayerGestureTutorial()) return;
    _openGestureTutorial(fromAutoTrigger: true);
  }

  void _pauseActiveMediaForTutorial() {
    if (_useNativePlayer) {
      try {
        _player.pause();
      } catch (_) {}
    } else {
      _webViewController?.runJavaScript(
        'var v = document.querySelector("video"); if (v && !v.paused) v.pause();',
      );
    }
  }

  void _openGestureTutorial({bool fromAutoTrigger = false}) {
    if (!mounted || _showGestureTutorial) return;
    // When auto-triggered on initial stream start, playback may still be starting
    // asynchronously, so remember to resume playback when the tutorial closes AND
    // pause unconditionally right now + after a short guard delay.
    _wasPlayingBeforeTutorial = fromAutoTrigger ? true : _isPlaying;
    setState(() {
      _showGestureTutorial = true;
      _isPlaying = false;
      _showControls = false;
      _isSidePanelOpen = false;
      _activePopup = _PlayerMiniPopup.none;
    });
    _pauseActiveMediaForTutorial();
    Future<void>.delayed(const Duration(milliseconds: 250), () {
      if (mounted && _showGestureTutorial) {
        _pauseActiveMediaForTutorial();
      }
    });
  }

  Future<void> _closeGestureTutorial(bool doNotShowAgain) async {
    if (doNotShowAgain) {
      await SettingsService.setHasSeenPlayerGestureTutorial(true);
    }
    if (!mounted) return;
    setState(() {
      _showGestureTutorial = false;
    });
    if (_wasPlayingBeforeTutorial) {
      if (_useNativePlayer) {
        try {
          _player.play();
        } catch (_) {}
      } else {
        _webViewController?.runJavaScript(
          'var v = document.querySelector("video"); if (v && v.paused) v.play();',
        );
      }
    }
  }

  void _seekTo(double seconds) {
    _resetControlsTimer();
    final wp = ref.read(watchPartyProvider);
    if (wp.isInRoom && !wp.canControlVideo) {
      final s = ref.read(appStringsProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.watchPartyHostOnlyControlNotice),
          backgroundColor: Colors.amber[900],
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    final target = Duration(milliseconds: (seconds * 1000).toInt());
    _position = target;
    _positionNotifier.value = target;
    if (_useNativePlayer) {
      _player.seek(target);
    } else {
      _webViewController?.runJavaScript(
        'var v = document.querySelector("video"); if (v) { v.currentTime = $seconds; }',
      );
    }

    if (wp.isInRoom && wp.canControlVideo) {
      ref.read(watchPartyProvider.notifier).updatePlayback(
            isPlaying: _isPlaying,
            positionSeconds: seconds,
            action: 'seek',
          );
    }
  }

  void _resetControlsTimer() {
    _controlsTimer?.cancel();
    // Auto-hide timer only dismisses player screen controls (top bar, scrubber, buttons)
    // and mini popups. The right side panel NEVER auto-closes (only closed manually by user).
    _controlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        if (_isHoveringSeekbar || _isScrubbingTouch) {
          _resetControlsTimer();
          return;
        }
        setState(() {
          _showControls = false;
          _activePopup = _PlayerMiniPopup.none;
        });
      }
    });
  }

  void _startWatchPartyHostSyncTimer() {
    _watchPartyHostSyncTimer?.cancel();
    _watchPartyHostSyncTimer =
        Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted) return;
      final wp = ref.read(watchPartyProvider);
      if (wp.isInRoom && wp.isHost && _isPlaying && !_isLoading) {
        ref.read(watchPartyProvider.notifier).updatePlayback(
              isPlaying: true,
              positionSeconds: _position.inMilliseconds / 1000.0,
              action: 'sync',
            );
      }
    });
  }

  void _onMouseHover(PointerHoverEvent event) {
    if (kIsWeb || !(Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
      return;
    }

    final currentPos = event.position;
    if (_lastMousePosition == null) {
      _lastMousePosition = currentPos;
      return;
    }

    final distance = (currentPos - _lastMousePosition!).distance;
    if (distance < _mouseMoveThreshold) {
      // Ignore vibration / sound acoustic mouse shaking
      return;
    }

    _lastMousePosition = currentPos;

    if (!_showControls) {
      setState(() {
        _showControls = true;
      });
    }
    _resetControlsTimer();
  }

  void _onMouseEnter(PointerEnterEvent event) {
    _lastMousePosition = event.position;
  }

  void _onMouseExit(PointerExitEvent event) {
    _lastMousePosition = null;
  }

  void _toggleControls() {
    if (_isLoading || _streamNotFound) {
      return; // Do not toggle controls while processing/searching server or when stream not found
    }
    if (_isScreenLocked) {
      _onLockedScreenTap();
      return;
    }
    if (_activePopup != _PlayerMiniPopup.none) {
      setState(() => _activePopup = _PlayerMiniPopup.none);
      _resetControlsTimer();
      return;
    }
    setState(() => _showControls = !_showControls);
    if (_showControls) {
      _resetControlsTimer();
    } else {
      _controlsTimer?.cancel();
    }
  }

  // ── Hold-for-2x Speed ──

  void _startHold2xSpeed() {
    if (_isLoading || _streamNotFound || _isScreenLocked || _isHolding2x) return;
    _speedBeforeHold = _playbackSpeed;
    setState(() => _isHolding2x = true);
    if (_useNativePlayer) {
      try {
        _player.setRate(2.0);
      } catch (_) {}
    } else {
      _webViewController?.runJavaScript(
        'var v = document.querySelector("video"); if (v) { v.playbackRate = 2.0; }',
      );
    }
  }

  void _stopHold2xSpeed() {
    if (!_isHolding2x) return;
    setState(() => _isHolding2x = false);
    if (_useNativePlayer) {
      try {
        _player.setRate(_speedBeforeHold);
      } catch (_) {}
    } else {
      _webViewController?.runJavaScript(
        'var v = document.querySelector("video"); if (v) { v.playbackRate = $_speedBeforeHold; }',
      );
    }
  }

  // ── Screen Lock (Prevent Accidental Touches) ──

  void _lockScreen() {
    final s = ref.read(appStringsProvider);
    _controlsTimer?.cancel();
    setState(() {
      _isScreenLocked = true;
      _showControls = false;
      _isSidePanelOpen = false;
      _activePopup = _PlayerMiniPopup.none;
      _showLockedOverlay = true;
    });
    _scheduleHideLockedOverlay();
    _showToastSubtitle(s.playerLockScreenToast);
  }

  void _unlockScreen() {
    final s = ref.read(appStringsProvider);
    _lockedOverlayTimer?.cancel();
    setState(() {
      _isScreenLocked = false;
      _showLockedOverlay = false;
      _showControls = true;
    });
    _resetControlsTimer();
    _showToastSubtitle(s.playerUnlockScreenToast);
  }

  void _onLockedScreenTap() {
    setState(() => _showLockedOverlay = !_showLockedOverlay);
    if (_showLockedOverlay) {
      _scheduleHideLockedOverlay();
    } else {
      _lockedOverlayTimer?.cancel();
    }
  }

  void _scheduleHideLockedOverlay() {
    _lockedOverlayTimer?.cancel();
    _lockedOverlayTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _isScreenLocked) {
        setState(() => _showLockedOverlay = false);
      }
    });
  }

  // ── Sleep Timer ──

  void _setSleepTimer(int? minutes, {bool endOfEpisode = false}) {
    final s = ref.read(appStringsProvider);
    _sleepTimer?.cancel();
    _sleepTimer = null;

    if (endOfEpisode) {
      setState(() {
        _sleepTimerMinutesSelected = -1;
        _sleepTimerRemaining = null;
        _sleepAtEndOfEpisode = true;
        _hasTriggeredEndOfEpisodeSleep = false;
        _activePopup = _PlayerMiniPopup.none;
      });
      _resetControlsTimer();
      _showToastSubtitle(
        s.playerSleepTimerActiveToast(s.playerSleepTimerEndOfEpisode),
      );
      return;
    }

    if (minutes == null || minutes <= 0) {
      setState(() {
        _sleepTimerMinutesSelected = null;
        _sleepTimerRemaining = null;
        _sleepAtEndOfEpisode = false;
        _hasTriggeredEndOfEpisodeSleep = false;
        _activePopup = _PlayerMiniPopup.none;
      });
      _resetControlsTimer();
      _showToastSubtitle(s.playerSleepTimerDisabledToast);
      return;
    }

    final initialDuration = Duration(minutes: minutes);
    setState(() {
      _sleepTimerMinutesSelected = minutes;
      _sleepTimerRemaining = initialDuration;
      _sleepAtEndOfEpisode = false;
      _hasTriggeredEndOfEpisodeSleep = false;
      _activePopup = _PlayerMiniPopup.none;
    });
    _resetControlsTimer();
    _showToastSubtitle(
      s.playerSleepTimerActiveToast(s.playerSleepTimerMinutes(minutes)),
    );

    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final currentRem = _sleepTimerRemaining;
      if (currentRem == null) {
        timer.cancel();
        return;
      }
      final nextSecs = currentRem.inSeconds - 1;
      if (nextSecs <= 0) {
        timer.cancel();
        _triggerSleepTimerPause();
      } else {
        setState(() {
          _sleepTimerRemaining = Duration(seconds: nextSecs);
        });
      }
    });
  }

  void _triggerSleepTimerPause({bool markEpisodeCompleted = false}) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    if (!mounted) return;

    setState(() {
      _sleepTimerMinutesSelected = null;
      _sleepTimerRemaining = null;
      _sleepAtEndOfEpisode = false;
    });

    try {
      if (_useNativePlayer) {
        _player.pause();
      } else {
        _webViewController?.runJavaScript(
          'var v = document.querySelector("video"); if (v) { v.pause(); }',
        );
        setState(() {
          _isWebPlaying = false;
          _isPlaying = false;
        });
      }
    } catch (_) {}

    _saveWatchHistory(
      force: true,
      markCompleted: markEpisodeCompleted ? true : null,
    );

    final s = ref.read(appStringsProvider);
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.78),
      builder: (ctx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 360),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.35),
                width: 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.bedtime_rounded,
                    color: AppColors.primary,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  s.playerSleepTimerExpiredTitle,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  s.playerSleepTimerExpiredDesc,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: TvFocusable(
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _handleExit(forceStop: true);
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            s.dialogExit,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: TvFocusable(
                        autofocus: true,
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _togglePlayPause();
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            s.playerSleepTimerResumeBtn,
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String? _formatSleepTimerBadge() {
    if (_sleepAtEndOfEpisode) {
      return 'EP';
    }
    final rem = _sleepTimerRemaining;
    if (rem == null) return null;
    final mins = rem.inMinutes;
    final secs = rem.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  // ── Desktop Fullscreen & Keyboard Shortcuts ──

  Future<void> _toggleDesktopFullscreen() async {
    if (!_isDesktopPlatform) return;
    try {
      final isFull = await windowManager.isFullScreen();
      final nextFull = !isFull;
      await windowManager.setFullScreen(nextFull);
      if (mounted) {
        setState(() => _isDesktopFullScreen = nextFull);
        final s = ref.read(appStringsProvider);
        _showToastSubtitle(
          nextFull
              ? s.playerFullscreenEnteredToast
              : s.playerFullscreenExitedToast,
        );
      }
    } catch (e) {
      debugPrint('[PlayerScreen] Fullscreen toggle error: $e');
    }
  }

  Future<void> _cycleSubtitleTrack() async {
    final s = ref.read(appStringsProvider);
    if (_availableSubtitles.isEmpty) {
      _showToastSubtitle(s.playerNoSubtitleFound);
      return;
    }
    if (_selectedSubtitle == null) {
      final first = _availableSubtitles.first;
      final ok = await _applySubtitle(first);
      if (ok && mounted) {
        _showToastSubtitle('${s.playerSubActiveToast(first.languageName)} (C)');
      }
      return;
    }
    final currentIndex = _availableSubtitles.indexWhere(
      (item) => item.id == _selectedSubtitle!.id,
    );
    if (currentIndex < 0 || currentIndex + 1 >= _availableSubtitles.length) {
      // Turn off subtitle at end of cycle
      ref.read(activeSubtitleCuesProvider.notifier).state = [];
      await _player.setSubtitleTrack(SubtitleTrack.no());
      if (mounted) {
        setState(() {
          _selectedSubtitle = null;
          _isSubtitleTranslated = false;
        });
        _showToastSubtitle('${s.playerDisableSubtitle} (C)');
      }
    } else {
      final nextSub = _availableSubtitles[currentIndex + 1];
      final ok = await _applySubtitle(nextSub);
      if (ok && mounted) {
        _showToastSubtitle(
          '${s.playerSubActiveToast(nextSub.languageName)} (C)',
        );
      }
    }
  }

  void _adjustPlaybackSpeedStep(int deltaDirection) {
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
    int currentIdx = speeds.indexWhere(
      (sp) => (_playbackSpeed - sp).abs() < 0.05,
    );
    if (currentIdx < 0) currentIdx = 2; // 1.0x
    final nextIdx = (currentIdx + deltaDirection).clamp(0, speeds.length - 1);
    final nextSpeed = speeds[nextIdx];
    _setPlaybackSpeed(nextSpeed);
    final s = ref.read(appStringsProvider);
    _showToastSubtitle('${s.playerSpeed}: ${nextSpeed}x');
  }

  void _openSidePanel([_SidePanelPage page = _SidePanelPage.main]) {
    _resetControlsTimer();
    setState(() {
      _sidePanelPage = page;
      _isSidePanelOpen = true;
      _showControls = true;
      _activePopup = _PlayerMiniPopup.none;
    });
  }

  void _closeSidePanel() {
    _resetControlsTimer();
    setState(() {
      _isSidePanelOpen = false;
    });
  }

  void _toggleSidePanel([_SidePanelPage page = _SidePanelPage.main]) {
    if (_isSidePanelOpen && _sidePanelPage == page) {
      _closeSidePanel();
    } else {
      _openSidePanel(page);
    }
  }

  void _navigateToSidePanelPage(_SidePanelPage page) {
    _resetControlsTimer();
    setState(() {
      _sidePanelPage = page;
    });
  }

  void _setPlaybackSpeed(double speed) {
    setState(() => _playbackSpeed = speed);
    if (_useNativePlayer) {
      try {
        _player.setRate(speed);
      } catch (e) {
        debugPrint('[PlayerScreen] Failed to set playback rate: $e');
      }
    } else {
      _webViewController?.runJavaScript(
        'var v = document.querySelector("video"); if (v) { v.playbackRate = $speed; }',
      );
    }
  }

  void _toggleFitMode() {
    _resetControlsTimer();
    setState(() {
      if (_fitMode == BoxFit.cover) {
        _fitMode = BoxFit.contain;
      } else if (_fitMode == BoxFit.contain) {
        _fitMode = BoxFit.fill;
      } else {
        _fitMode = BoxFit.cover;
      }
    });
  }

  bool get _isCurrentlyOfflineMode {
    final activePath = _currentLocalVideoPath ?? widget.localVideoPath;
    return activePath != null && activePath.isNotEmpty;
  }

  NextEpisodeCandidate? _resolveNextEpisodeCandidate() {
    if (_currentSeason == null || _currentEpisode == null) return null;

    final downloads = ref.read(downloadManagerProvider);
    final offlineCandidate = OfflineNextEpisodeResolver.findNextOfflineEpisode(
      allDownloads: downloads,
      tmdbId: widget.tmdbId ?? _currentTmdbId,
      seriesTitle: widget.title,
      currentSeason: _currentSeason!,
      currentEpisode: _currentEpisode!,
    );

    if (_isCurrentlyOfflineMode) {
      return offlineCandidate;
    }

    if (_tvSeasonMetadataLoaded) {
      final nextCoords =
          OfflineNextEpisodeResolver.resolveOnlineNextCoordinates(
        currentSeason: _currentSeason!,
        currentEpisode: _currentEpisode!,
        seasonEpisodeCounts: _tvSeasonEpisodeCounts,
      );
      if (nextCoords == null) return null;

      if (offlineCandidate != null &&
          offlineCandidate.season == nextCoords.season &&
          offlineCandidate.episode == nextCoords.episode) {
        return offlineCandidate;
      }

      if (_cachedOnlineNextEpisode != null &&
          _cachedOnlineNextEpisode!.season == nextCoords.season &&
          _cachedOnlineNextEpisode!.episode == nextCoords.episode) {
        return _cachedOnlineNextEpisode;
      }

      return NextEpisodeCandidate(
        season: nextCoords.season,
        episode: nextCoords.episode,
        title: 'Episode ${nextCoords.episode}',
        stillPath:
            _currentBackdropPath ?? widget.backdropPath ?? widget.posterPath,
        isOffline: false,
      );
    }

    if (offlineCandidate != null &&
        offlineCandidate.season == _currentSeason &&
        offlineCandidate.episode == _currentEpisode! + 1) {
      return offlineCandidate;
    }

    final nextEp = _currentEpisode! + 1;
    return NextEpisodeCandidate(
      season: _currentSeason!,
      episode: nextEp,
      title: 'Episode $nextEp',
      stillPath: _currentBackdropPath ?? widget.backdropPath ?? widget.posterPath,
      isOffline: false,
    );
  }

  Future<void> _playNextEpisode() async {
    if (_isSwitchingEpisode) return;
    _isSwitchingEpisode = true;

    final candidate = _resolveNextEpisodeCandidate();
    if (candidate == null) {
      _isSwitchingEpisode = false;
      return;
    }

    _saveWatchHistory(force: true, markCompleted: true);
    _lastHistorySaveTime = DateTime.now();

    _currentSeason = candidate.season;
    _currentEpisode = candidate.episode;
    _currentEpisodeTitle = candidate.title;
    _currentEpisodeName = candidate.isOffline ? candidate.title : null;
    _currentOverview = null;
    _cachedOnlineNextEpisode = null;
    _isManualServerSelection = false;
    _skipIntroDismissedForCurrentItem = false;
    _skipIntroEval = SkipIntroEvaluation.hidden;
    _loadCommunitySkipIntroTiming();
    if (!candidate.isOffline) {
      _fetchOverviewIfNeeded();
    _loadCommunityNextEpisodeTiming();
    _loadCommunitySkipIntroTiming();
    }

    if (mounted) {
      setState(() {
        _nextEpisodeButtonVisible = false;
        _nextEpisodeCountdownSecs = null;
        _autoPlayCancelledForCurrentEpisode = false;
        _hasTriggeredEndOfEpisodeSleep = false;
        _showControls = false;
        _isSidePanelOpen = false;
        _activePopup = _PlayerMiniPopup.none;
        _isLoading = true;
        _loadingStep = _PlayerLoadingStep.preparingEpisode;
        _customLoadingStatus = null;
      });
    }

    try {
      await _player.setVolume(0.0);
      await _player.pause();
      await _player.stop();
    } catch (e) {
      debugPrint(
        '[PlayerScreen] Error stopping native player on next episode: $e',
      );
    }

    try {
      await _webViewController?.runJavaScript(
        'var v = document.querySelector("video"); if (v) { v.pause(); v.src = ""; v.load(); }',
      );
      await _webViewController?.loadRequest(Uri.parse('about:blank'));
      _webViewController = null;
    } catch (e) {
      debugPrint('[PlayerScreen] Error clearing webview on next episode: $e');
    }

    ref.read(activeSubtitleCuesProvider.notifier).state = [];
    _availableSubtitles = [];
    _streamSubtitles = [];
    _selectedSubtitle = null;
    _isSubtitleTranslated = false;

    _position = Duration.zero;
    _positionNotifier.value = Duration.zero;
    _duration = Duration.zero;
    _hasRestoredPosition = false;
    _hasAutoPlayedNext = false;
    _hasAppliedDefaultQuality = false;
    _initialPositionMs = null;
    _activePopup = _PlayerMiniPopup.none;

    String? nextLocalVideo;
    String? nextLocalSub;
    if (candidate.offlineItem != null) {
      final f = File(candidate.offlineItem!.videoPath);
      if (f.existsSync()) {
        nextLocalVideo = candidate.offlineItem!.videoPath;
        nextLocalSub = candidate.offlineItem!.subtitlePath;
      }
    }

    _currentLocalVideoPath = nextLocalVideo;
    _currentLocalSubtitlePath = nextLocalSub;

    try {
      await _player.setVolume(_volume);
    } catch (_) {}

    if (!mounted) {
      _isSwitchingEpisode = false;
      return;
    }

    try {
      if (_currentLocalVideoPath != null && _currentLocalVideoPath!.isNotEmpty) {
        await _initOfflinePlayback();
      } else {
        await _initOnlineStreaming();
      }
    } catch (e) {
      debugPrint('[PlayerScreen] Failed to start next episode: $e');
    } finally {
      _isSwitchingEpisode = false;
    }
  }

  Widget _buildNextEpisodeCountdownWidget(AppStrings s) {
    final candidate = _resolveNextEpisodeCandidate();
    if (candidate == null) return const SizedBox.shrink();

    return AutoNextEpisodeCard(
      key: ValueKey(
        'tv_next_ep_card_${candidate.season}_${candidate.episode}_${_nextEpisodeCountdownSecs ?? 0}',
      ),
      candidate: candidate,
      countdownSeconds: _nextEpisodeCountdownSecs,
      totalCountdownSeconds: 10,
      s: s,
      onPlayNow: _playNextEpisode,
      onSetTiming: _canPromptCommunityNextTiming
          ? () => _openSidePanel(_SidePanelPage.nextEpisodeTiming)
          : null,
      onCancel: () {
        setState(() {
          _autoPlayCancelledForCurrentEpisode = true;
          _nextEpisodeCountdownSecs = null;
          _nextEpisodeButtonVisible = false;
        });
        _showToastSubtitle(s.playerAutoPlayCancelledToast);
      },
    );
  }

  Widget _buildSleepTimerMiniPopup(AppStrings s) {
    final presets = <({int? minutes, bool endOfEp, String label})>[
      (minutes: null, endOfEp: false, label: s.playerSleepTimerOff),
      (minutes: 15, endOfEp: false, label: s.playerSleepTimerMinutes(15)),
      (minutes: 30, endOfEp: false, label: s.playerSleepTimerMinutes(30)),
      (minutes: 45, endOfEp: false, label: s.playerSleepTimerMinutes(45)),
      (minutes: 60, endOfEp: false, label: s.playerSleepTimerMinutes(60)),
      (
        minutes: -1,
        endOfEp: true,
        label: s.playerSleepTimerEndOfEpisode,
      ),
    ];

    final badge = _formatSleepTimerBadge();

    return _buildMiniPopupContainer(
      width: 265,
      title: s.playerSleepTimerTitle,
      icon: Icons.bedtime_rounded,
      trailing: badge != null
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  color: AppColors.primary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: presets.map((preset) {
          final isSelected = preset.endOfEp
              ? _sleepAtEndOfEpisode
              : (preset.minutes == null
                    ? (!_sleepAtEndOfEpisode &&
                          _sleepTimerMinutesSelected == null)
                    : _sleepTimerMinutesSelected == preset.minutes);

          return TvFocusable(
            onTap: () => _setSleepTimer(
              preset.minutes,
              endOfEpisode: preset.endOfEp,
            ),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 8,
              ),
              margin: const EdgeInsets.only(bottom: 4),
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.primary.withValues(alpha: 0.18)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    isSelected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 16,
                    color: isSelected
                        ? AppColors.primary
                        : AppColors.textMuted,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      preset.label,
                      style: TextStyle(
                        color: isSelected ? AppColors.primary : Colors.white,
                        fontSize: 12,
                        fontWeight: isSelected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) return '$hours:$minutes:$seconds';
    return '$minutes:$seconds';
  }

  // ── Semi-Transparent Mini Popups Builders ──

  Widget _buildQualityMiniPopup(AppStrings s) {
    const qualities = ['Auto', '1080p', '720p', '480p', '360p'];

    return _buildMiniPopupContainer(
      width: 250,
      title: s.playerQualityTitle,
      icon: Iconsax.video_play,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8, left: 4),
            child: Text(
              '${s.playerQualityTitle}: $_resolutionLabel',
              style: TextStyle(
                color: AppColors.primary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ...qualities.map((q) {
            final isSelected = _currentQuality == q;
            String label = q == 'Auto' ? s.playerQualityAutoAdaptive : '$q HD';
            if (q == '1080p') label = '1080p FHD (${s.playerQualityClear})';
            if (q == '720p') label = '720p HD (${s.playerQualityStandard})';
            if (q == '480p') label = '480p SD (${s.playerQualityDataSaver})';
            if (q == '360p') label = '360p ${s.playerQualityLow} (< 500 Kbps)';

            return InkWell(
              onTap: () => _setQuality(q),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                margin: const EdgeInsets.only(bottom: 4),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.primary.withValues(alpha: 0.18)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      isSelected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 16,
                      color: isSelected
                          ? AppColors.primary
                          : AppColors.textMuted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: isSelected ? AppColors.primary : AppColors.textPrimary,
                          fontSize: 12,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildVolumeMiniPopup(AppStrings s) {
    return _buildMiniPopupContainer(
      width: 270,
      title: s.playerVolumeTitle,
      icon: Icons.volume_up_rounded,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _volume > 100.0
                    ? 'Boost: ${_volume.toInt()}%'
                    : 'Level: ${_volume.toInt()}%',
                style: TextStyle(
                  color: _volume > 100.0 ? AppColors.primary : AppColors.textPrimary,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              if (_volume > 100.0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    s.playerAudioBoost,
                    style: TextStyle(
                      color: AppColors.primary,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              activeTrackColor: _volume > 100.0
                  ? AppColors.primary
                  : AppColors.textPrimary,
            ),
            child: Slider(
              value: _volume,
              min: 0.0,
              max: 150.0,
              divisions: 30,
              onChanged: _setVolume,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildVolumePresetChip(s.playerVolumeMute, 0.0),
              _buildVolumePresetChip('100%', 100.0),
              _buildVolumePresetChip('125%', 125.0),
              _buildVolumePresetChip('150%', 150.0),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildVolumePresetChip(String label, double val) {
    final isSelected = (_volume - val).abs() < 1.0;
    return InkWell(
      onTap: () => _setVolume(val),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.black : AppColors.textPrimary,
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _buildSubtitleMiniPopup(AppStrings s) {
    return _buildMiniPopupContainer(
      width: 350,
      title: _isShowingSubtitleSettingsInPopup
          ? s.playerSubSettingsTitle
          : s.playerSubtitleTrack,
      icon: _isShowingSubtitleSettingsInPopup
          ? Iconsax.setting_2
          : Iconsax.subtitle,
      leading: _isShowingSubtitleSettingsInPopup
          ? GestureDetector(
              onTap: () =>
                  setState(() => _isShowingSubtitleSettingsInPopup = false),
              child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(
                  Icons.arrow_back_rounded,
                  color: AppColors.textPrimary,
                  size: 18,
                ),
              ),
            )
          : null,
      trailing: !_isShowingSubtitleSettingsInPopup
          ? GestureDetector(
              onTap: () =>
                  setState(() => _isShowingSubtitleSettingsInPopup = true),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Iconsax.setting_2,
                      size: 12,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      s.playerSubSettings,
                      style: TextStyle(
                        color: AppColors.primary,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 280),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (Widget child, Animation<double> animation) {
          final isSettings = child.key == const ValueKey('sub_settings_view');
          final inTween = Tween<Offset>(
            begin: isSettings
                ? const Offset(0.35, 0.0)
                : const Offset(-0.35, 0.0),
            end: Offset.zero,
          );
          return SlideTransition(
            position: inTween.animate(
              CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
            ),
            child: FadeTransition(opacity: animation, child: child),
          );
        },
        child: _isShowingSubtitleSettingsInPopup
            ? _buildSubtitleSettingsContent(
                s,
                key: const ValueKey('sub_settings_view'),
              )
            : _buildSubtitleTracksContent(
                s,
                key: const ValueKey('sub_tracks_view'),
              ),
      ),
    );
  }

  Widget _buildSubtitleSettingsMiniPopup(AppStrings s) {
    return _buildSubtitleMiniPopup(s);
  }

  Widget _buildSubtitleTracksContent(AppStrings s, {Key? key}) {
    final targetLangCode = _getTargetTranslateLang();
    final targetLangObj = SubtitleLanguageCatalog.findByCode(targetLangCode);

    return Column(
      key: key,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Option: Matikan Subtitle
        InkWell(
          onTap: () async {
            ref.read(activeSubtitleCuesProvider.notifier).state = [];
            await _player.setSubtitleTrack(SubtitleTrack.no());
            setState(() {
              _selectedSubtitle = null;
              _isSubtitleTranslated = false;
              _activePopup = _PlayerMiniPopup.none;
              _isShowingSubtitleSettingsInPopup = false;
            });
            _resetControlsTimer();
          },
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: _selectedSubtitle == null
                  ? AppColors.primary.withValues(alpha: 0.18)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(
                  _selectedSubtitle == null
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 16,
                  color: _selectedSubtitle == null
                      ? AppColors.primary
                      : AppColors.textMuted,
                ),
                const SizedBox(width: 10),
                Text(
                  s.playerDisableSubtitle,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),

        // 2. Menu "Atur Subtitle" (Ditempatkan di atas agar langsung terlihat & mudah dijangkau di layar HP landscape, tanpa border, dengan chevron right)
        const SizedBox(height: 4),
        InkWell(
          onTap: () => setState(() => _isShowingSubtitleSettingsInPopup = true),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.subtleFillStrong,
              borderRadius: BorderRadius.circular(10),
              // TANPA BORDER
            ),
            child: Row(
              children: [
                Icon(
                  Iconsax.setting_2,
                  size: 16,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    s.playerSubSettings,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: AppColors.primary,
                ),
              ],
            ),
          ),
        ),

        // 3. Menu "Upload Subtitle" (Pilih file .srt / .vtt dari penyimpanan lokal)
        const SizedBox(height: 4),
        InkWell(
          onTap: _pickAndUploadSubtitle,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.subtleFillStrong,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.file_upload_outlined,
                  size: 16,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        s.playerUploadSubtitle,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        s.playerUploadSubtitleHint,
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.add_circle_outline_rounded,
                  size: 16,
                  color: AppColors.primary,
                ),
              ],
            ),
          ),
        ),

        // Border pembatas yang smooth
        Divider(color: AppColors.hairline, height: 16),

        // 3. 1-Tap Auto-Translate Action (TANPA BORDER, border pembatas smooth)
        if (_selectedSubtitle != null &&
            _selectedSubtitle!.language.toLowerCase() !=
                targetLangCode.toLowerCase()) ...[
          if (_isAutoTranslating) ...[
            LinearProgressIndicator(
              value: _translationProgress > 0 ? _translationProgress : null,
              color: AppColors.primary,
              backgroundColor: AppColors.surfaceElevated,
            ),
            const SizedBox(height: 6),
            Center(
              child: Text(
                s.playerTranslatingTo(targetLangObj.name),
                style: TextStyle(color: AppColors.primary, fontSize: 11),
              ),
            ),
          ] else ...[
            InkWell(
              onTap: () {
                _applyAndAutoTranslateSubtitle(
                  _selectedSubtitle!,
                  targetLang: targetLangCode,
                );
              },
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  vertical: 8,
                  horizontal: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  // TANPA BORDER!
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Iconsax.magic_star,
                      color: AppColors.primary,
                      size: 14,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _isSubtitleTranslated
                          ? s.playerTranslateActive(
                              targetLangCode.toUpperCase(),
                            )
                          : s.playerTranslateTo(targetLangObj.name),
                      style: TextStyle(
                        color: AppColors.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          Divider(color: AppColors.hairline, height: 16),
        ],

        // 4. Subtitle tracks list (fluid dan ikut scroll penuh dalam mini popup)
        if (_availableSubtitles.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: Text(
                s.playerNoSubtitleFound,
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                ),
              ),
            ),
          )
        else
          ..._availableSubtitles.map((sub) {
            final isSelected = _selectedSubtitle?.id == sub.id;
            final isCustom =
                sub.id.startsWith('uploaded_') || sub.language == 'custom';
            final isPreferred =
                sub.language.toLowerCase() == targetLangCode.toLowerCase();

            return InkWell(
              onTap: () async {
                final success = await _applySubtitle(sub);
                if (!success && mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        s.playerFailedDownloadSub(sub.languageName),
                      ),
                      backgroundColor: AppColors.error,
                    ),
                  );
                }
                setState(() {
                  _activePopup = _PlayerMiniPopup.none;
                  _isShowingSubtitleSettingsInPopup = false;
                });
                _resetControlsTimer();
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                margin: const EdgeInsets.only(bottom: 4),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.primary.withValues(alpha: 0.18)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      isSelected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 16,
                      color: isSelected
                          ? AppColors.primary
                          : AppColors.textMuted,
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: isCustom
                            ? AppColors.primary.withValues(alpha: 0.25)
                            : (isPreferred
                                ? AppColors.success.withValues(alpha: 0.25)
                                : AppColors.surfaceElevated),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        isCustom
                            ? s.tr('UPLOAD', 'CUSTOM', 'कस्टम')
                            : sub.language.toUpperCase(),
                        style: TextStyle(
                          color: isCustom
                              ? AppColors.primary
                              : (isPreferred
                                  ? AppColors.success
                                  : AppColors.textSecondary),
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        sub.fileName.isNotEmpty
                            ? sub.fileName
                            : sub.languageName,
                        style: TextStyle(
                          color: isSelected ? AppColors.primary : AppColors.textPrimary,
                          fontSize: 12,
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildSubtitleSettingsContent(AppStrings s, {Key? key}) {
    final style = ref.watch(subtitleStyleProvider);
    final notifier = ref.read(subtitleStyleProvider.notifier);
    final is1080pDesktopOrTv = is1080pOrHigherDesktopOrTv(context, isTv: gIsTv);
    final effectivePt = is1080pDesktopOrTv
        ? (style.fontSize * 1.5).round()
        : style.fontSize.round();

    return Column(
      key: key,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Segmented Navigation Tabs ──
        Container(
          margin: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: AppColors.subtleFill,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: AppColors.hairline,
              width: 0.8,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: _buildSubTabButton(
                  label: s.playerTabSync,
                  icon: Icons.timer_outlined,
                  isSelected: _subtitleSettingsTab == 0,
                  onTap: () => setState(() => _subtitleSettingsTab = 0),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _buildSubTabButton(
                  label: s.playerTabAppearance,
                  icon: Icons.palette_outlined,
                  isSelected: _subtitleSettingsTab == 1,
                  onTap: () => setState(() => _subtitleSettingsTab = 1),
                ),
              ),
            ],
          ),
        ),

        // ── Tab Contents ──
        if (_subtitleSettingsTab == 0) ...[
          // ── TAB 0: ATUR WAKTU (TIMING & SYNCHRONIZATION) ──
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              children: [
                // Timing Offset Card
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  decoration: BoxDecoration(
                    color: AppColors.subtleFill,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: style.syncOffsetMs != 0
                          ? AppColors.primary.withValues(alpha: 0.4)
                          : AppColors.hairline,
                      width: 0.8,
                    ),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            s.tr('Status Sinkronisasi', 'Sync Status', 'सिंक स्थिति'),
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: style.syncOffsetMs == 0
                                  ? AppColors.success.withValues(alpha: 0.18)
                                  : (style.syncOffsetMs > 0
                                      ? AppColors.primary.withValues(alpha: 0.18)
                                      : Colors.blueAccent.withValues(alpha: 0.18)),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              style.syncOffsetMs == 0
                                  ? s.tr('Tepat Waktu', 'On Time', 'समय पर')
                                  : (style.syncOffsetMs > 0
                                      ? s.tr('Terlambat', 'Delayed', 'देरी से')
                                      : s.tr('Lebih Awal', 'Advanced', 'पहले')),
                              style: TextStyle(
                                color: style.syncOffsetMs == 0
                                    ? AppColors.success
                                    : (style.syncOffsetMs > 0
                                        ? AppColors.primary
                                        : Colors.blueAccent),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        style.syncOffsetMs == 0
                            ? s.tr('0.00 detik', '0.00 seconds', '0.00 सेकंड')
                            : '${style.syncOffsetMs > 0 ? "+" : ""}${(style.syncOffsetMs / 1000.0).toStringAsFixed(2)} ${s.tr("detik", "seconds", "सेकंड")}',
                        style: GoogleFonts.plusJakartaSans(
                          color: style.syncOffsetMs != 0
                              ? AppColors.primary
                              : AppColors.textPrimary,
                          fontSize: 26,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        style.syncOffsetMs == 0
                            ? s.tr(
                                'Subtitle sinkron dengan audio stream',
                                'Subtitle synchronized with audio stream',
                                'सबटाइटल ऑडियो स्ट्रीम के साथ सिंक है',
                              )
                            : (style.syncOffsetMs > 0
                                ? s.tr(
                                    'Subtitle dimunculkan lebih lambat',
                                    'Subtitle appears later',
                                    'सबटाइटल बाद में दिखाई देता है',
                                  )
                                : s.tr(
                                    'Subtitle dimunculkan lebih cepat',
                                    'Subtitle appears earlier',
                                    'सबटाइटल पहले दिखाई देता है',
                                  )),
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Quick Stepper Buttons Row
                Row(
                  children: [
                    _buildTimingStepButton(
                      '-0.5s',
                      () => notifier.adjustSyncOffset(-500),
                    ),
                    const SizedBox(width: 6),
                    _buildTimingStepButton(
                      '-0.1s',
                      () => notifier.adjustSyncOffset(-100),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      flex: 3,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: notifier.resetSyncOffset,
                          borderRadius: BorderRadius.circular(8),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            decoration: BoxDecoration(
                              color: style.syncOffsetMs == 0
                                  ? AppColors.subtleFill
                                  : AppColors.primary.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: style.syncOffsetMs == 0
                                    ? AppColors.hairline
                                    : AppColors.primary,
                                width: 0.8,
                              ),
                            ),
                            child: Center(
                              child: Text(
                                'Reset (0s)',
                                style: TextStyle(
                                  color: style.syncOffsetMs == 0
                                      ? AppColors.textSecondary
                                      : AppColors.primary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _buildTimingStepButton(
                      '+0.1s',
                      () => notifier.adjustSyncOffset(100),
                    ),
                    const SizedBox(width: 6),
                    _buildTimingStepButton(
                      '+0.5s',
                      () => notifier.adjustSyncOffset(500),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Continuous Slider
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    activeTrackColor: AppColors.primary,
                    inactiveTrackColor: AppColors.hairline,
                    thumbColor: AppColors.primary,
                    overlayColor: AppColors.primary.withValues(alpha: 0.2),
                  ),
                  child: Slider(
                    value: (style.syncOffsetMs / 1000.0).clamp(-5.0, 5.0),
                    min: -5.0,
                    max: 5.0,
                    divisions: 100,
                    onChanged: (val) {
                      final ms = (val * 1000).round();
                      notifier.adjustSyncOffset(ms - style.syncOffsetMs);
                    },
                  ),
                ),
                const SizedBox(height: 10),

                // Helper Tip Card
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.subtleFill,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppColors.hairline,
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        color: AppColors.textMuted,
                        size: 14,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.tr(
                            'Tekan [-] jika subtitle muncul terlambat dari ucapan aktor, atau [+] jika subtitle muncul mendahului suara.',
                            'Tap [-] if subtitle appears after dialogue, or [+] if subtitle appears before dialogue.',
                            'यदि सबटाइटल संवाद के बाद आता है तो [-] दबाएं, या यदि पहले आता है तो [+] दबाएं।',
                          ),
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 11,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          // ── TAB 1: TAMPILAN (APPEARANCE & STYLING) ──

          // 1. Ukuran Font
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: AppColors.hairline,
                  width: 0.8,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSubtitleSectionHeader(
                  icon: Icons.format_size_rounded,
                  title: s.tr('Ukuran Font', 'Font Size', 'फ़ॉन्ट आकार'),
                  valueLabel: is1080pDesktopOrTv
                      ? s.tr(
                          '$effectivePt pt (1080p+ Aktif)',
                          '$effectivePt pt (1080p+ Active)',
                          '$effectivePt pt (1080p+ सक्रिय)',
                        )
                      : '$effectivePt pt',
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _buildPresetPill(
                      label: s.tr('Kecil', 'Small', 'छोटा'),
                      isSelected: (style.fontSize - 16.0).abs() < 1.0,
                      onTap: () => notifier.updateFontSize(16.0),
                    ),
                    const SizedBox(width: 6),
                    _buildPresetPill(
                      label: s.tr('Sedang', 'Medium', 'मध्यम'),
                      isSelected: (style.fontSize - 20.0).abs() < 1.0,
                      onTap: () => notifier.updateFontSize(20.0),
                    ),
                    const SizedBox(width: 6),
                    _buildPresetPill(
                      label: s.tr('Besar', 'Large', 'बड़ा'),
                      isSelected: (style.fontSize - 24.0).abs() < 1.0,
                      onTap: () => notifier.updateFontSize(24.0),
                    ),
                    const SizedBox(width: 6),
                    _buildPresetPill(
                      label: s.tr('Ekstra', 'Extra', 'अतिरिक्त'),
                      isSelected: (style.fontSize - 28.0).abs() < 1.0,
                      onTap: () => notifier.updateFontSize(28.0),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    activeTrackColor: AppColors.primary,
                    inactiveTrackColor: AppColors.hairline,
                    thumbColor: AppColors.primary,
                    overlayColor: AppColors.primary.withValues(alpha: 0.2),
                  ),
                  child: Slider(
                    value: style.fontSize.clamp(14.0, 30.0),
                    min: 14.0,
                    max: 30.0,
                    divisions: 8,
                    onChanged: (v) => notifier.updateFontSize(v),
                  ),
                ),
              ],
            ),
          ),

          // 2. Warna Teks
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: AppColors.hairline,
                  width: 0.8,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSubtitleSectionHeader(
                  icon: Icons.palette_outlined,
                  title: s.tr('Warna Teks', 'Text Color', 'टेक्स्ट का रंग'),
                  valueLabel: _getColorName(style.textColor, s),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _buildColorCard(
                      s.tr('Putih', 'White', 'सफ़ेद'),
                      const Color(0xFFFFFFFF),
                      style.textColor,
                      notifier,
                    ),
                    const SizedBox(width: 8),
                    _buildColorCard(
                      s.tr('Kuning', 'Yellow', 'पीला'),
                      const Color(0xFFFFD700),
                      style.textColor,
                      notifier,
                    ),
                    const SizedBox(width: 8),
                    _buildColorCard(
                      s.tr('Cyan', 'Cyan', 'सियान'),
                      const Color(0xFF00E5FF),
                      style.textColor,
                      notifier,
                    ),
                    const SizedBox(width: 8),
                    _buildColorCard(
                      s.tr('Hijau', 'Green', 'हरा'),
                      const Color(0xFF00E676),
                      style.textColor,
                      notifier,
                    ),
                  ],
                ),
              ],
            ),
          ),

          // 3. Latar Belakang Teks (Background Opacity)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: AppColors.hairline,
                  width: 0.8,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSubtitleSectionHeader(
                  icon: Icons.layers_outlined,
                  title: s.tr('Latar Belakang Teks', 'Text Background', 'टेक्स्ट बैकग्राउंड'),
                  valueLabel: '${(style.backgroundOpacity * 100).toInt()}%',
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _buildPresetPill(
                      label: s.tr('Mati (0%)', 'None (0%)', 'बंद (0%)'),
                      isSelected: (style.backgroundOpacity - 0.0).abs() < 0.05,
                      onTap: () => notifier.updateBackgroundOpacity(0.0),
                    ),
                    const SizedBox(width: 6),
                    _buildPresetPill(
                      label: s.tr('Tipis (30%)', 'Thin (30%)', 'हल्का (30%)'),
                      isSelected: (style.backgroundOpacity - 0.3).abs() < 0.08,
                      onTap: () => notifier.updateBackgroundOpacity(0.3),
                    ),
                    const SizedBox(width: 6),
                    _buildPresetPill(
                      label: s.tr('Sedang', 'Medium', 'मध्यम'),
                      isSelected: (style.backgroundOpacity - 0.65).abs() < 0.08,
                      onTap: () => notifier.updateBackgroundOpacity(0.65),
                    ),
                    const SizedBox(width: 6),
                    _buildPresetPill(
                      label: s.tr('Pekat', 'Solid', 'गहरा'),
                      isSelected: (style.backgroundOpacity - 0.9).abs() < 0.08,
                      onTap: () => notifier.updateBackgroundOpacity(0.9),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    activeTrackColor: AppColors.primary,
                    inactiveTrackColor: AppColors.hairline,
                    thumbColor: AppColors.primary,
                    overlayColor: AppColors.primary.withValues(alpha: 0.2),
                  ),
                  child: Slider(
                    value: style.backgroundOpacity.clamp(0.0, 1.0),
                    min: 0.0,
                    max: 1.0,
                    divisions: 20,
                    onChanged: (v) => notifier.updateBackgroundOpacity(v),
                  ),
                ),
              ],
            ),
          ),

          // 4. Garis Tepi Teks (Outline / Stroke)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: AppColors.hairline,
                  width: 0.8,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSubtitleSectionHeader(
                  icon: Icons.border_style_rounded,
                  title: s.tr('Garis Tepi (Outline)', 'Text Outline', 'टेक्स्ट आउटलाइन'),
                  valueLabel: '${style.strokeWidth.toStringAsFixed(1)} px',
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _buildPresetPill(
                      label: s.tr('Mati (0)', 'None (0)', 'बंद (0)'),
                      isSelected: (style.strokeWidth - 0.0).abs() < 0.2,
                      onTap: () => notifier.updateStrokeWidth(0.0),
                    ),
                    const SizedBox(width: 6),
                    _buildPresetPill(
                      label: s.tr('Tipis', 'Thin', 'पतला'),
                      isSelected: (style.strokeWidth - 1.5).abs() < 0.3,
                      onTap: () => notifier.updateStrokeWidth(1.5),
                    ),
                    const SizedBox(width: 6),
                    _buildPresetPill(
                      label: s.tr('Standar', 'Standard', 'मानक'),
                      isSelected: (style.strokeWidth - 2.5).abs() < 0.3,
                      onTap: () => notifier.updateStrokeWidth(2.5),
                    ),
                    const SizedBox(width: 6),
                    _buildPresetPill(
                      label: s.tr('Tebal', 'Thick', 'मोटा'),
                      isSelected: (style.strokeWidth - 4.0).abs() < 0.3,
                      onTap: () => notifier.updateStrokeWidth(4.0),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    activeTrackColor: AppColors.primary,
                    inactiveTrackColor: AppColors.hairline,
                    thumbColor: AppColors.primary,
                    overlayColor: AppColors.primary.withValues(alpha: 0.2),
                  ),
                  child: Slider(
                    value: style.strokeWidth.clamp(0.0, 5.0),
                    min: 0.0,
                    max: 5.0,
                    divisions: 10,
                    onChanged: (v) => notifier.updateStrokeWidth(v),
                  ),
                ),
              ],
            ),
          ),

          // 5. Posisi Vertikal Subtitle (Bottom Offset)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: AppColors.hairline,
                  width: 0.8,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSubtitleSectionHeader(
                  icon: Icons.vertical_align_bottom_rounded,
                  title: s.tr('Posisi Vertikal', 'Vertical Position', 'लंबवत स्थिति'),
                  valueLabel: '${style.bottomOffset.toInt()} px',
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _buildPresetPill(
                      label: s.tr('Bawah (20)', 'Bottom (20)', 'नीचे (20)'),
                      isSelected: (style.bottomOffset - 20.0).abs() < 3.0,
                      onTap: () => notifier.updateBottomOffset(20.0),
                    ),
                    const SizedBox(width: 6),
                    _buildPresetPill(
                      label: s.tr('Standar (32)', 'Default (32)', 'मानक (32)'),
                      isSelected: (style.bottomOffset - 32.0).abs() < 3.0,
                      onTap: () => notifier.updateBottomOffset(32.0),
                    ),
                    const SizedBox(width: 6),
                    _buildPresetPill(
                      label: s.tr('Tinggi (48)', 'Raised (48)', 'ऊँचा (48)'),
                      isSelected: (style.bottomOffset - 48.0).abs() < 3.0,
                      onTap: () => notifier.updateBottomOffset(48.0),
                    ),
                    const SizedBox(width: 6),
                    _buildPresetPill(
                      label: s.tr('Atas (70)', 'High (70)', 'शीर्ष (70)'),
                      isSelected: (style.bottomOffset - 70.0).abs() < 3.0,
                      onTap: () => notifier.updateBottomOffset(70.0),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    activeTrackColor: AppColors.primary,
                    inactiveTrackColor: AppColors.hairline,
                    thumbColor: AppColors.primary,
                    overlayColor: AppColors.primary.withValues(alpha: 0.2),
                  ),
                  child: Slider(
                    value: style.bottomOffset.clamp(10.0, 100.0),
                    min: 10.0,
                    max: 100.0,
                    divisions: 18,
                    onChanged: (v) => notifier.updateBottomOffset(v),
                  ),
                ),
              ],
            ),
          ),

          // 6. Reset Appearance Button
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => notifier.resetAppearance(),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    color: AppColors.subtleFill,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppColors.hairline,
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.refresh_rounded,
                        size: 14,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        s.tr(
                          'Kembalikan Tampilan Default',
                          'Reset Appearance to Default',
                          'डिफ़ॉल्ट दिखावट रीसेट करें',
                        ),
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSubtitleSectionHeader({
    required IconData icon,
    required String title,
    required String valueLabel,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: AppColors.primary),
            const SizedBox(width: 6),
            Text(
              title,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            valueLabel,
            style: TextStyle(
              color: AppColors.primary,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  String _getColorName(Color color, AppStrings s) {
    final argb = color.toARGB32();
    if (argb == const Color(0xFFFFFFFF).toARGB32()) {
      return s.tr('Putih', 'White', 'सफ़ेद');
    } else if (argb == const Color(0xFFFFD700).toARGB32()) {
      return s.tr('Kuning', 'Yellow', 'पीला');
    } else if (argb == const Color(0xFF00E5FF).toARGB32()) {
      return s.tr('Cyan', 'Cyan', 'सियान');
    } else if (argb == const Color(0xFF00E676).toARGB32()) {
      return s.tr('Hijau', 'Green', 'हरा');
    }
    return s.tr('Kustom', 'Custom', 'कस्टम');
  }

  Widget _buildSubTabButton({
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: isSelected ? Colors.black : AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: isSelected ? Colors.black : AppColors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTimingStepButton(String label, VoidCallback onTap) {
    return Expanded(
      flex: 2,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              color: AppColors.subtleFill,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: AppColors.hairline,
                width: 0.8,
              ),
            ),
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPresetPill({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.primary.withValues(alpha: 0.2)
                  : AppColors.subtleFill,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isSelected
                    ? AppColors.primary
                    : AppColors.hairline,
                width: 0.8,
              ),
            ),
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  color: isSelected ? AppColors.primary : AppColors.textSecondary,
                  fontSize: 10,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildColorCard(
    String name,
    Color color,
    Color currentColor,
    dynamic notifier,
  ) {
    final isSelected = color.toARGB32() == currentColor.toARGB32();
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => notifier.updateTextColor(color),
          borderRadius: BorderRadius.circular(8),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.primary.withValues(alpha: 0.18)
                  : AppColors.subtleFill,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isSelected
                    ? AppColors.primary
                    : AppColors.hairline,
                width: 0.8,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSelected ? AppColors.primary : AppColors.textMuted,
                      width: 1.2,
                    ),
                  ),
                  child: isSelected
                      ? const Center(
                          child: Icon(
                            Icons.check,
                            size: 12,
                            color: Colors.black,
                          ),
                        )
                      : null,
                ),
                const SizedBox(height: 5),
                Text(
                  name,
                  style: TextStyle(
                    color: isSelected ? AppColors.primary : AppColors.textSecondary,
                    fontSize: 10,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildServerMiniPopup(AppStrings s) {
    return _buildMiniPopupContainer(
      width: 300,
      title: s.playerServerTitle,
      icon: Icons.dns_rounded,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8, left: 4),
            child: Text(
              s.playerServerDesc,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 11,
              ),
            ),
          ),
          ..._availableServers.map((srv) {
            final isSelected = _currentServer.id == srv.id;
            return InkWell(
              onTap: () => _switchServer(srv),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                margin: const EdgeInsets.only(bottom: 4),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.primary.withValues(alpha: 0.18)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  border: isSelected
                      ? Border.all(
                          color: AppColors.primary.withValues(alpha: 0.5),
                        )
                      : null,
                ),
                child: Row(
                  children: [
                    Icon(
                      isSelected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 16,
                      color: isSelected
                          ? AppColors.primary
                          : AppColors.textMuted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            srv.name,
                            style: TextStyle(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.textPrimary,
                              fontSize: 12,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                          Text(
                            srv.description,
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 10,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: srv.isDirectHls
                            ? const Color(0xFF00E676).withValues(alpha: 0.15)
                            : AppColors.subtleFillStrong,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        srv.isDirectHls ? 'DIRECT' : 'HD',
                        style: TextStyle(
                          color: srv.isDirectHls
                              ? AppColors.success
                              : AppColors.textSecondary,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildMiniPopupContainer({
    required double width,
    required String title,
    required IconData icon,
    required Widget child,
    Widget? leading,
    Widget? trailing,
  }) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final maxPopupHeight = (screenHeight - 64).clamp(180.0, 520.0);

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          width: width,
          constraints: BoxConstraints(maxHeight: maxPopupHeight),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: AppColors.surface.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: AppColors.hairline,
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: AppColors.isLight ? 0.16 : 0.5,
                ),
                blurRadius: 18,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header (Pinned)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (leading != null) ...[
                        leading,
                        const SizedBox(width: 6),
                      ],
                      Icon(icon, color: AppColors.primary, size: 16),
                      const SizedBox(width: 8),
                      Text(
                        title,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (trailing != null) ...[
                        trailing,
                        const SizedBox(width: 8),
                      ],
                      GestureDetector(
                        onTap: () {
                          setState(() {
                            _activePopup = _PlayerMiniPopup.none;
                            _isShowingSubtitleSettingsInPopup = false;
                          });
                          _resetControlsTimer();
                        },
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: AppColors.subtleFillStrong,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.close,
                            color: AppColors.textSecondary,
                            size: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── YouTube-Style Right Side Panel Implementation ──

  Widget _buildSidePanel(AppStrings s, double drawerWidth, double totalHeight) {
    String title;
    IconData icon;
    switch (_sidePanelPage) {
      case _SidePanelPage.main:
        title = s.tr('Pengaturan', 'Settings', 'सेटिंग्स');
        icon = Iconsax.setting_2;
        break;
      case _SidePanelPage.quality:
        title = s.playerQualityTitle;
        icon = Icons.high_quality_rounded;
        break;
      case _SidePanelPage.audio:
        title = s.playerAudioAndVolume;
        icon = Icons.volume_up_rounded;
        break;
      case _SidePanelPage.subtitleTrack:
        title = s.playerSubtitleTrack;
        icon = Iconsax.subtitle;
        break;
      case _SidePanelPage.subtitleSettings:
        title = s.playerSubSettingsTitle;
        icon = Iconsax.setting_2;
        break;
      case _SidePanelPage.server:
        title = s.playerServerTitle;
        icon = Icons.dns_rounded;
        break;
      case _SidePanelPage.speed:
        title = s.playerSpeed;
        icon = Icons.speed_rounded;
        break;
      case _SidePanelPage.info:
        title = s.playerInfoTitle;
        icon = Iconsax.info_circle;
        break;
      case _SidePanelPage.watchParty:
        title = s.watchPartyTitle;
        icon = Iconsax.people;
        break;
      case _SidePanelPage.ratingPrompt:
        title = s.tr('Rating & Saran', 'Rating & Feedback', 'रेटिंग और सुझाव');
        icon = Icons.star_rounded;
        break;
      case _SidePanelPage.nextEpisodeTiming:
        title = s.nextEpTimingTitle;
        icon = Icons.timer_outlined;
        break;
      case _SidePanelPage.skipIntroTiming:
        title = s.skipIntroPanelTitle;
        icon = Icons.fast_forward_rounded;
        break;
    }

    final isSubPage = _sidePanelPage != _SidePanelPage.main &&
        _sidePanelPage != _SidePanelPage.info &&
        _sidePanelPage != _SidePanelPage.watchParty &&
        _sidePanelPage != _SidePanelPage.ratingPrompt &&
        _sidePanelPage != _SidePanelPage.nextEpisodeTiming &&
        _sidePanelPage != _SidePanelPage.skipIntroTiming;

    return Container(
      width: drawerWidth,
      height: totalHeight,
      decoration: BoxDecoration(
        color: AppColors.background,
        border: Border(
          left: BorderSide(color: AppColors.hairline, width: 0.8),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: AppColors.isLight ? 0.18 : 0.8),
            blurRadius: 20,
            offset: const Offset(-4, 0),
          ),
        ],
      ),
      child: SafeArea(
        left: false,
        child: Column(
          children: [
            // ── Panel Header ──
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
              child: Row(
                children: [
                  if (isSubPage) ...[
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () =>
                            _navigateToSidePanelPage(_SidePanelPage.main),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Icon(
                            Icons.arrow_back_rounded,
                            color: AppColors.textPrimary,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(icon, color: AppColors.primary, size: 16),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Text(
                      title,
                      style: GoogleFonts.plusJakartaSans(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: _closeSidePanel,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.close_rounded,
                          color: AppColors.textSecondary,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(color: AppColors.hairline, height: 1),

            // ── Slide Transition Body ──
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) {
                  final isMain = child.key == const ValueKey('panel_main');
                  final beginOffset = isMain
                      ? const Offset(-0.25, 0.0)
                      : const Offset(0.25, 0.0);
                  return SlideTransition(
                    position:
                        Tween<Offset>(
                          begin: beginOffset,
                          end: Offset.zero,
                        ).animate(
                          CurvedAnimation(
                            parent: animation,
                            curve: Curves.easeOutCubic,
                          ),
                        ),
                    child: FadeTransition(opacity: animation, child: child),
                  );
                },
                child: _buildSidePanelCurrentView(s),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSidePanelCurrentView(AppStrings s) {
    switch (_sidePanelPage) {
      case _SidePanelPage.main:
        return _buildSidePanelMainMenu(s, key: const ValueKey('panel_main'));
      case _SidePanelPage.quality:
        return _buildSidePanelQuality(s, key: const ValueKey('panel_quality'));
      case _SidePanelPage.audio:
        return _buildSidePanelAudio(s, key: const ValueKey('panel_audio'));
      case _SidePanelPage.subtitleTrack:
        return _buildSidePanelSubtitleTrack(
          s,
          key: const ValueKey('panel_sub_track'),
        );
      case _SidePanelPage.subtitleSettings:
        return _buildSidePanelSubtitleSettings(
          s,
          key: const ValueKey('panel_sub_settings'),
        );
      case _SidePanelPage.server:
        return _buildSidePanelServer(s, key: const ValueKey('panel_server'));
      case _SidePanelPage.speed:
        return _buildSidePanelSpeed(s, key: const ValueKey('panel_speed'));
      case _SidePanelPage.info:
        return _buildSidePanelInfo(s, key: const ValueKey('panel_info'));
      case _SidePanelPage.watchParty:
        return _buildSidePanelWatchParty(
          s,
          key: const ValueKey('panel_watch_party'),
        );
      case _SidePanelPage.ratingPrompt:
        final prompt = _activeRatingPrompt;
        if (prompt == null) {
          return const SizedBox.shrink(key: ValueKey('panel_rating_empty'));
        }
        return AppRatingModal(
          key: ValueKey('panel_rating_${prompt.promptId}'),
          config: prompt,
          isSidePanel: true,
          onClose: _closeSidePanel,
        );
      case _SidePanelPage.nextEpisodeTiming:
        final tmdbId = widget.tmdbId ?? _currentTmdbId ?? 0;
        return NextEpisodeTimingPanel(
          key: ValueKey('panel_next_ep_timing_${tmdbId}_${_currentSeason ?? 0}'),
          tmdbId: tmdbId,
          season: _currentSeason ?? 1,
          episode: _currentEpisode,
          seriesTitle: widget.title,
          currentPosition: _position,
          totalDuration: _duration,
          s: s,
          onSubmitted: (timing) {
            if (mounted) {
              setState(() {
                _communityNextTiming = timing;
                _communityTimingLoaded = true;
              });
            }
            _closeSidePanel();
            _showToastSubtitle(
              s.nextEpTimingSavedToast(
                NextEpisodeTimingService.formatLeadDuration(
                  timing.secondsBeforeEnd,
                ),
              ),
            );
          },
          onSkip: () {
            NextEpisodeTimingService.markSeriesPrompted(tmdbId);
            _closeSidePanel();
          },
        );
      case _SidePanelPage.skipIntroTiming:
        final tmdbId = widget.tmdbId ?? _currentTmdbId ?? 0;
        return SkipIntroTimingPanel(
          key: ValueKey(
            'panel_skip_intro_${_effectiveMediaType}_${tmdbId}_${_currentSeason ?? 0}',
          ),
          mediaType: _effectiveMediaType,
          tmdbId: tmdbId,
          season: _currentSeason ?? 0,
          episode: _currentEpisode,
          title: widget.title,
          currentPosition: _position,
          totalDuration: _duration,
          s: s,
          onSubmitted: (timing) {
            if (mounted) {
              setState(() {
                _communitySkipIntro = timing;
                _skipIntroLoaded = true;
                _skipIntroDismissedForCurrentItem = false;
              });
            }
            _closeSidePanel();
            _showToastSubtitle(
              s.skipIntroSavedToast(
                SkipIntroTimingService.formatTimestamp(timing.introEndSeconds),
              ),
            );
          },
          onSkip: () {
            SkipIntroTimingService.markPrompted(_effectiveMediaType, tmdbId);
            _closeSidePanel();
          },
        );
    }
  }

  Widget _buildSidePanelWatchParty(AppStrings s, {required Key key}) {
    final media = WatchPartyMedia(
      title: widget.title,
      mediaType: (_currentSeason != null || _currentEpisode != null)
          ? 'tv'
          : (widget.mediaType ?? 'movie'),
      tmdbId: widget.tmdbId ?? _currentTmdbId ?? 0,
      imdbId: widget.imdbId,
      season: _currentSeason,
      episode: _currentEpisode,
      episodeTitle: (_currentEpisodeName != null &&
              _currentEpisodeName!.isNotEmpty)
          ? _currentEpisodeName
          : (_currentEpisodeTitle ?? widget.episodeTitle),
      posterPath: _currentPosterPath ?? widget.posterPath,
      backdropPath: _currentBackdropPath ?? widget.backdropPath,
    );

    return WatchPartySideView(
      key: key,
      media: media,
      onClose: _closeSidePanel,
      onRoomCreatedOrJoined: (roomCode, targetMedia) {
        _closeSidePanel();
        ref.read(watchPartyProvider.notifier).toggleChatPanel(true);

        // If joined a room with a different media, navigate smoothly to that media
        final currentTmdb = widget.tmdbId ?? _currentTmdbId ?? 0;
        final currentEp = _currentEpisode;
        final isDifferentMedia = (targetMedia.tmdbId != 0 &&
                targetMedia.tmdbId != currentTmdb) ||
            (targetMedia.episode != null && targetMedia.episode != currentEp);

        if (isDifferentMedia) {
          context.pushReplacement(
            '/player',
            extra: {
              'title': targetMedia.title,
              'tmdbId': targetMedia.tmdbId,
              'imdbId': targetMedia.imdbId,
              'mediaType': targetMedia.mediaType,
              'season': targetMedia.season,
              'episode': targetMedia.episode,
              'episodeTitle': targetMedia.episodeTitle,
              'posterPath': targetMedia.posterPath,
              'backdropPath': targetMedia.backdropPath,
            },
          );
        }
      },
    );
  }

  Widget _buildSidePanelInfo(AppStrings s, {Key? key}) {
    final isTv = _currentSeason != null || _currentEpisode != null;
    final imagePath = _currentBackdropPath ?? _currentPosterPath;
    final hasImage = imagePath != null && imagePath.isNotEmpty;
    final imageUrl = hasImage
        ? (imagePath.startsWith('http')
            ? imagePath
            : ApiConstants.imageUrl(
                imagePath,
                size: ApiConstants.backdropMedium,
              ))
        : null;

    final hasSynopsis =
        _currentOverview != null && _currentOverview!.trim().isNotEmpty;

    return ListView(
      key: key,
      padding: EdgeInsets.zero,
      children: [
        // ── Top Media Banner with Black Gradient Overlay ──
        SizedBox(
          width: double.infinity,
          height: 155,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Background Image or Solid Obsidian Fallback
              if (imageUrl != null)
                CachedNetworkImage(
                  imageUrl: imageUrl,
                  fit: BoxFit.cover,
                  placeholder: (context, url) => Container(
                    color: AppColors.background,
                    child: Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                  errorWidget: (context, url, error) => Container(
                    color: AppColors.background,
                    child: Center(
                      child: Icon(
                        Iconsax.video,
                        color: AppColors.textMuted,
                        size: 38,
                      ),
                    ),
                  ),
                )
              else
                Container(
                  color: AppColors.background,
                  child: Center(
                    child: Icon(
                      Iconsax.video,
                      color: AppColors.textMuted,
                      size: 38,
                    ),
                  ),
                ),

              // Smooth Pure Black Gradient Overlay blending with background
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        AppColors.background.withValues(alpha: 0.88),
                        AppColors.background.withValues(alpha: 0.15),
                        AppColors.background,
                      ],
                      stops: const [0.0, 0.45, 1.0],
                    ),
                  ),
                ),
              ),

              // Media Type Chip
              Positioned(
                top: 10,
                left: 14,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.isLight
                        ? AppColors.surface.withValues(alpha: 0.92)
                        : Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: AppColors.hairline,
                      width: 0.6,
                    ),
                  ),
                  child: Text(
                    isTv ? 'TV Series' : 'Movie',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // ── Details Body: Title, Episode, and Synopsis ──
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Main Media Title
              Text(
                widget.title,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                  height: 1.25,
                ),
              ),

              // Specific Episode Title if available
              if (_currentEpisodeTitle != null &&
                  _currentEpisodeTitle!.isNotEmpty) ...[
                const SizedBox(height: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.3),
                      width: 0.6,
                    ),
                  ),
                  child: Text(
                    _currentEpisodeTitle!,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 14),
              Divider(color: AppColors.hairline, height: 1),
              const SizedBox(height: 14),

              // Section Header: "Sinopsis" / "Synopsis"
              Row(
                children: [
                  Icon(
                    Iconsax.document_text,
                    size: 14,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    s.playerSynopsisTitle,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Synopsis Content or Placeholder
              if (hasSynopsis)
                Text(
                  _currentOverview!,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    height: 1.55,
                    color: AppColors.textPrimary,
                  ),
                )
              else
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 18,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.subtleFill,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.hairline, width: 0.8),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        Iconsax.info_circle,
                        size: 24,
                        color: AppColors.textMuted.withValues(alpha: 0.6),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        s.playerNoSynopsis,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                          height: 1.45,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSidePanelMainMenu(AppStrings s, {Key? key}) {
    return ListView(
      key: key,
      padding: EdgeInsets.zero,
      children: [
        // 1. Kualitas Video
        _buildSidePanelMenuItem(
          icon: Icons.high_quality_rounded,
          title: s.playerQualityTitle,
          subtitle: _resolutionLabel,
          onTap: () => _navigateToSidePanelPage(_SidePanelPage.quality),
        ),

        // 2. Audio & Volume
        Builder(
          builder: (_) {
            final volText = _volume == 0
                ? s.tr('Bisu (Muted)', 'Muted', 'म्यूट')
                : '${_volume.toInt()}%${_volume > 100.0 ? s.tr(' • Boost Aktif', ' • Boost Active', ' • बूस्ट सक्रिय') : ''}';
            final audioSummary = _activeAudioSummary(s);
            final combinedSub = audioSummary.isNotEmpty
                ? '$volText • $audioSummary'
                : volText;
            return _buildSidePanelMenuItem(
              icon: _volume == 0
                  ? Icons.volume_off_rounded
                  : (_volume > 100.0
                        ? Icons.volume_up_rounded
                        : Icons.volume_down_rounded),
              title: s.playerAudioAndVolume,
              subtitle: combinedSub,
              onTap: () => _navigateToSidePanelPage(_SidePanelPage.audio),
            );
          },
        ),

        // 3. Subtitle Track
        _buildSidePanelMenuItem(
          icon: Iconsax.subtitle,
          title: s.playerSubtitleTrack,
          subtitle: _selectedSubtitle != null
              ? '${_selectedSubtitle!.language.toUpperCase()} • ${_selectedSubtitle!.fileName.isNotEmpty ? _selectedSubtitle!.fileName : _selectedSubtitle!.languageName}'
              : s.playerDisableSubtitle,
          onTap: () => _navigateToSidePanelPage(_SidePanelPage.subtitleTrack),
        ),

        // 4. Subtitle Settings
        _buildSidePanelMenuItem(
          icon: Iconsax.setting_2,
          title: s.playerSubSettingsTitle,
          subtitle: '${s.playerTabSync} & ${s.playerTabAppearance}',
          onTap: () =>
              _navigateToSidePanelPage(_SidePanelPage.subtitleSettings),
        ),

        // 5. Server Streaming (Online only)
        if (_currentLocalVideoPath == null && widget.localVideoPath == null)
          _buildSidePanelMenuItem(
            icon: Icons.dns_rounded,
            title: s.playerServerTitle,
            subtitle: _currentServer.name,
            onTap: () => _navigateToSidePanelPage(_SidePanelPage.server),
          ),

        // 6. Playback Speed
        _buildSidePanelMenuItem(
          icon: Icons.speed_rounded,
          title: s.playerSpeed,
          subtitle: _playbackSpeed == 1.0
              ? 'Normal (1.0x)'
              : '${_playbackSpeed}x',
          onTap: () => _navigateToSidePanelPage(_SidePanelPage.speed),
        ),

        if ((widget.tmdbId ?? _currentTmdbId ?? 0) > 0)
          _buildSidePanelMenuItem(
            icon: Icons.fast_forward_rounded,
            title: s.skipIntroPanelTitle,
            subtitle: _communitySkipIntro != null
                ? '→ ${SkipIntroTimingService.formatTimestamp(_communitySkipIntro!.introEndSeconds)}'
                : s.skipIntroDefaultLabel,
            onTap: () =>
                _navigateToSidePanelPage(_SidePanelPage.skipIntroTiming),
          ),

        // 7. Interactive Control / Gesture Guide Replay
        _buildSidePanelMenuItem(
          icon: _isDesktopPlatform
              ? Icons.keyboard_rounded
              : Icons.touch_app_rounded,
          title: s.playerGestureGuideTitle,
          subtitle: _isDesktopPlatform
              ? s.playerGestureGuideSubtitleDesktop
              : s.playerGestureGuideSubtitleMobile,
          onTap: _openGestureTutorial,
        ),
      ],
    );
  }

  Widget _buildSidePanelMenuItem({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    Widget? trailing,
  }) {
    return TvFocusable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      scaleOnFocus: 1.0,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: AppColors.hairline, width: 0.8),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: AppColors.primary, size: 17),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.plusJakartaSans(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            trailing ??
                Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.textMuted,
                  size: 20,
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildSidePanelQuality(AppStrings s, {Key? key}) {
    final videoTracks = _player.state.tracks.video;
    final List<String> qualities;
    if (videoTracks.length > 1) {
      final Set<String> heights = {};
      for (final track in videoTracks) {
        if (track.h != null && track.h! > 0) {
          heights.add('${track.h}p');
        }
      }
      final sortedHeights = heights.toList()
        ..sort((a, b) {
          final intA = int.tryParse(a.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
          final intB = int.tryParse(b.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
          return intB.compareTo(intA);
        });
      qualities = ['Auto', ...sortedHeights];
    } else {
      qualities = const ['Auto', '1080p', '720p', '480p', '360p'];
    }

    return ListView(
      key: key,
      padding: EdgeInsets.zero,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: AppColors.hairline, width: 0.8),
            ),
          ),
          child: Text(
            '${s.playerQualityTitle}: $_resolutionLabel',
            style: TextStyle(
              color: AppColors.primary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        ...qualities.map((q) {
          final isSelected = _currentQuality == q;
          String label = q == 'Auto' ? s.playerQualityAutoAdaptive : '$q HD';
          if (q == '1080p') label = '1080p FHD (${s.playerQualityClear})';
          if (q == '720p') label = '720p HD (${s.playerQualityStandard})';
          if (q == '480p') label = '480p SD (${s.playerQualityDataSaver})';
          if (q == '360p') label = '360p ${s.playerQualityLow} (< 500 Kbps)';

          return Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => _setQuality(q),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 13,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: AppColors.hairline, width: 0.8),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isSelected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 18,
                      color: isSelected
                          ? AppColors.primary
                          : AppColors.textMuted,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: isSelected ? AppColors.primary : AppColors.textPrimary,
                          fontSize: 13,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                    if (isSelected)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          s.tr('AKTIF', 'ACTIVE', 'सक्रिय'),
                          style: TextStyle(
                            color: AppColors.primary,
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildSidePanelAudio(AppStrings s, {Key? key}) {
    final isOffline =
        (_currentLocalVideoPath != null &&
            _currentLocalVideoPath!.isNotEmpty) ||
        (widget.localVideoPath != null && widget.localVideoPath!.isNotEmpty);
    final embeddedOptions = _embeddedAudioOptions;
    final alternateDubs = _alternateDubbingOptions;
    final hasAnyAudioOptions =
        embeddedOptions.isNotEmpty || alternateDubs.isNotEmpty;
    final hasMultipleAudio =
        (embeddedOptions.length + alternateDubs.length) > 1;

    return ListView(
      key: key,
      padding: EdgeInsets.zero,
      children: [
        // Volume Level & Status
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: AppColors.hairline, width: 0.8),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(
                        _volume == 0
                            ? Icons.volume_off_rounded
                            : (_volume > 100.0
                                  ? Icons.volume_up_rounded
                                  : Icons.volume_down_rounded),
                        color: _volume > 100.0
                            ? AppColors.primary
                            : AppColors.textPrimary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _volume > 100.0
                            ? '${s.playerVolume}: ${_volume.toInt()}% (Boost)'
                            : '${s.playerVolume}: ${_volume.toInt()}%',
                        style: TextStyle(
                          color: _volume > 100.0
                              ? AppColors.primary
                              : AppColors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  if (_volume > 100.0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '+${(_volume - 100).toInt()}% BOOST',
                        style: TextStyle(
                          color: AppColors.primary,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 4,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 7,
                  ),
                  activeTrackColor: _volume > 100.0
                      ? AppColors.primary
                      : AppColors.textPrimary,
                  inactiveTrackColor: AppColors.hairline,
                  thumbColor: _volume > 100.0
                      ? AppColors.primary
                      : AppColors.textPrimary,
                  overlayColor: AppColors.primary.withValues(alpha: 0.2),
                ),
                child: Slider(
                  value: _volume,
                  min: 0.0,
                  max: 150.0,
                  divisions: 30,
                  onChanged: _setVolume,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _buildSidePanelVolumeChip(s.playerVolumeMute, 0.0),
                  const SizedBox(width: 6),
                  _buildSidePanelVolumeChip('50%', 50.0),
                  const SizedBox(width: 6),
                  _buildSidePanelVolumeChip('100%', 100.0),
                  const SizedBox(width: 6),
                  _buildSidePanelVolumeChip('125%', 125.0),
                  const SizedBox(width: 6),
                  _buildSidePanelVolumeChip('150%', 150.0),
                ],
              ),
            ],
          ),
        ),

        // Audio Tracks & Dubbing Section Header
        if (_useNativePlayer) ...[
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: AppColors.hairline, width: 0.8),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    s.playerAudioEmbeddedSection,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                if (!isOffline)
                  if (_isScanningDubbing)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 11,
                          height: 11,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.6,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          s.playerAudioScanningDubbing,
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    )
                  else
                    TvFocusable(
                      onTap: () => _discoverAudioDubbing(forceRescan: true),
                      borderRadius: BorderRadius.circular(6),
                      scaleOnFocus: 1.0,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.refresh_rounded,
                              size: 13,
                              color: AppColors.primary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              s.playerAudioRescanDubbing,
                              style: TextStyle(
                                color: AppColors.primary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
          ),

          // Embedded / Instant Audio Tracks on Current Stream
          ...embeddedOptions.map(
            (option) => _buildAudioOptionRow(s, option),
          ),

          // Discovered Dubbed Audio Sources from Other Links / Servers
          if (alternateDubs.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: AppColors.hairline, width: 0.8),
                ),
              ),
              child: Text(
                s.playerAudioDubbingSourcesSection,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5,
                ),
              ),
            ),
            ...alternateDubs.map(
              (option) => _buildAudioOptionRow(s, option),
            ),
          ],

          // Subtle status when only original audio is available
          if (!hasMultipleAudio &&
              !_isScanningDubbing &&
              (_hasScannedDubbing || isOffline || !hasAnyAudioOptions))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Text(
                s.playerAudioOnlyOriginal,
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11.5,
                  height: 1.4,
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildAudioOptionRow(AppStrings s, DiscoveredAudioOption option) {
    final isSelected = _isAudioOptionActive(option);
    final label = option.localizedLabel(s);
    final subtitle = option.localizedSubtitle(s);
    final isSwitchingThis =
        _isSwitchingAudioStream &&
        option.sourceType == AudioTrackSourceType.dubbedProviderStream;

    return TvFocusable(
      onTap: isSwitchingThis ? null : () => _selectAudioOption(option),
      borderRadius: BorderRadius.circular(8),
      scaleOnFocus: 1.0,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: AppColors.hairline, width: 0.8),
          ),
        ),
        child: Row(
          children: [
            Icon(
              isSelected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 18,
              color: isSelected ? AppColors.primary : AppColors.textMuted,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: isSelected ? AppColors.primary : AppColors.textPrimary,
                      fontSize: 13,
                      fontWeight: isSelected
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (subtitle != null && subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            if (isSelected)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  s.playerAudioActiveLabel,
                  style: TextStyle(
                    color: AppColors.primary,
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSidePanelVolumeChip(String label, double targetVal) {
    final isSelected = (_volume - targetVal).abs() < 2.0;
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _setVolume(targetVal),
          borderRadius: BorderRadius.circular(6),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.primary.withValues(alpha: 0.2)
                  : AppColors.subtleFill,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isSelected ? AppColors.primary : AppColors.hairline,
                width: 0.8,
              ),
            ),
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  color: isSelected ? AppColors.primary : AppColors.textSecondary,
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSidePanelSubtitleTrack(AppStrings s, {Key? key}) {
    final targetLangCode = _getTargetTranslateLang();
    final targetLangObj = SubtitleLanguageCatalog.findByCode(targetLangCode);

    return ListView(
      key: key,
      padding: EdgeInsets.zero,
      children: [
        // 1. Matikan Subtitle
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () async {
              ref.read(activeSubtitleCuesProvider.notifier).state = [];
              await _player.setSubtitleTrack(SubtitleTrack.no());
              setState(() {
                _selectedSubtitle = null;
                _isSubtitleTranslated = false;
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: AppColors.hairline, width: 0.8),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _selectedSubtitle == null
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 18,
                    color: _selectedSubtitle == null
                        ? AppColors.primary
                        : AppColors.textMuted,
                  ),
                  const SizedBox(width: 14),
                  Text(
                    s.playerDisableSubtitle,
                    style: TextStyle(
                      color: _selectedSubtitle == null
                          ? AppColors.primary
                          : AppColors.textPrimary,
                      fontSize: 13,
                      fontWeight: _selectedSubtitle == null
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // 2. Action: Atur Subtitle (Slide ke Subtitle Settings)
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () =>
                _navigateToSidePanelPage(_SidePanelPage.subtitleSettings),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: AppColors.hairline, width: 0.8),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Iconsax.setting_2,
                    size: 17,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      s.playerSubSettings,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: AppColors.primary,
                  ),
                ],
              ),
            ),
          ),
        ),

        // 3. Action: Upload Subtitle (Unggah File Subtitle .srt / .vtt)
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: _pickAndUploadSubtitle,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: AppColors.hairline, width: 0.8),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.file_upload_outlined,
                    size: 18,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.playerUploadSubtitle,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.playerUploadSubtitleHint,
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.add_circle_outline_rounded,
                    size: 18,
                    color: AppColors.primary,
                  ),
                ],
              ),
            ),
          ),
        ),

        // 3. 1-Tap Auto-Translate Action
        if (_selectedSubtitle != null &&
            _selectedSubtitle!.language.toLowerCase() !=
                targetLangCode.toLowerCase()) ...[
          if (_isAutoTranslating) ...[
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  LinearProgressIndicator(
                    value: _translationProgress > 0
                        ? _translationProgress
                        : null,
                    color: AppColors.primary,
                    backgroundColor: AppColors.surfaceElevated,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.playerTranslatingTo(targetLangObj.name),
                    style: TextStyle(
                      color: AppColors.primary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () {
                  _applyAndAutoTranslateSubtitle(
                    _selectedSubtitle!,
                    targetLang: targetLangCode,
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: AppColors.hairline, width: 0.8),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Iconsax.magic_star,
                        color: AppColors.primary,
                        size: 16,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _isSubtitleTranslated
                              ? s.playerTranslateActive(
                                  targetLangCode.toUpperCase(),
                                )
                              : s.playerTranslateTo(targetLangObj.name),
                          style: TextStyle(
                            color: AppColors.primary,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],

        // 4. Subtitle Tracks Header
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: AppColors.hairline, width: 0.8),
            ),
          ),
          child: Text(
            s.tr('Daftar Subtitle Tersedia', 'Available Subtitles', 'उपलब्ध सबटाइटल'),
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
        ),

        // Subtitle tracks
        if (_availableSubtitles.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(
                s.playerNoSubtitleFound,
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                ),
              ),
            ),
          )
        else
          ..._availableSubtitles.map((sub) {
            final isSelected = _selectedSubtitle?.id == sub.id;
            final isCustom =
                sub.id.startsWith('uploaded_') || sub.language == 'custom';
            final isPreferred =
                sub.language.toLowerCase() == targetLangCode.toLowerCase();

            return Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () async {
                  final success = await _applySubtitle(sub);
                  if (!success && mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          s.playerFailedDownloadSub(sub.languageName),
                        ),
                        backgroundColor: AppColors.error,
                      ),
                    );
                  }
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: AppColors.hairline, width: 0.8),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isSelected
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 16,
                        color: isSelected
                            ? AppColors.primary
                            : AppColors.textMuted,
                      ),
                      const SizedBox(width: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: isCustom
                              ? AppColors.primary.withValues(alpha: 0.25)
                              : (isPreferred
                                  ? AppColors.success.withValues(alpha: 0.25)
                                  : AppColors.surfaceElevated),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          isCustom
                              ? s.tr('UPLOAD', 'CUSTOM', 'कस्टम')
                              : sub.language.toUpperCase(),
                          style: TextStyle(
                            color: isCustom
                                ? AppColors.primary
                                : (isPreferred
                                    ? AppColors.success
                                    : AppColors.textSecondary),
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          sub.fileName.isNotEmpty
                              ? sub.fileName
                              : sub.languageName,
                          style: TextStyle(
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.textPrimary,
                            fontSize: 12,
                            fontWeight: isSelected
                                ? FontWeight.w600
                                : FontWeight.normal,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildSidePanelSubtitleSettings(AppStrings s, {Key? key}) {
    return SingleChildScrollView(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: _buildSubtitleSettingsContent(s),
    );
  }

  Widget _buildSidePanelServer(AppStrings s, {Key? key}) {
    return ListView(
      key: key,
      padding: EdgeInsets.zero,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: AppColors.hairline, width: 0.8),
            ),
          ),
          child: Text(
            s.playerServerDesc,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 11,
            ),
          ),
        ),
        ..._availableServers.map((srv) {
          final isSelected = _currentServer.id == srv.id;
          return Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => _switchServer(srv),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 13,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: AppColors.hairline, width: 0.8),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isSelected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 18,
                      color: isSelected
                          ? AppColors.primary
                          : AppColors.textMuted,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            srv.name,
                            style: TextStyle(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.textPrimary,
                              fontSize: 13,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            srv.description,
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isSelected)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          s.tr('AKTIF', 'ACTIVE', 'सक्रिय'),
                          style: TextStyle(
                            color: AppColors.primary,
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildSidePanelSpeed(AppStrings s, {Key? key}) {
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

    return ListView(
      key: key,
      padding: EdgeInsets.zero,
      children: speeds.map((sp) {
        final isSelected = (_playbackSpeed - sp).abs() < 0.05;
        final label = sp == 1.0 ? '1.0x (Normal)' : '${sp}x';

        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _setPlaybackSpeed(sp),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: AppColors.hairline, width: 0.8),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isSelected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 18,
                    color: isSelected ? AppColors.primary : AppColors.textMuted,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: isSelected ? AppColors.primary : AppColors.textPrimary,
                        fontSize: 13,
                        fontWeight: isSelected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                  if (isSelected)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        s.isIndonesian ? 'AKTIF' : 'ACTIVE',
                        style: TextStyle(
                          color: AppColors.primary,
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildStreamNotFoundOverlay(AppStrings s) {
    return Container(
      color: Colors.black.withValues(alpha: 0.96),
      child: SafeArea(
        child: Stack(
          children: [
            // Top back button so user can exit immediately
            Positioned(
              top: 8,
              left: 16,
              child: IconButton(
                onPressed: _handleExit,
                icon: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.arrow_back,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
            ),
            // Center content
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.primary.withValues(alpha: 0.3),
                            width: 1.5,
                          ),
                        ),
                        child: Icon(
                          Icons.videocam_off_rounded,
                          color: AppColors.primary,
                          size: 38,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        widget.title,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        s.playerStreamNotFoundTitle,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppColors.primary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        s.playerStreamNotFoundMessage,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.72),
                          fontSize: 12.5,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 12,
                        runSpacing: 10,
                        children: [
                          ElevatedButton.icon(
                            onPressed: () {
                              final webServer = _availableServers.firstWhere(
                                (srv) => !srv.isDirectHls,
                                orElse: () =>
                                    SmartStreamService.fallbackWebServers.first,
                              );
                              setState(() {
                                _streamNotFound = false;
                              });
                              _switchServer(webServer);
                            },
                            icon: Icon(Icons.public_rounded, size: 16),
                            label: Text(
                              s.tr(
                                'Coba Server Web (VidLink)',
                                'Try Web Server (VidLink)',
                                'वेब सर्वर आज़माएं (VidLink)',
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () =>
                                _openSidePanel(_SidePanelPage.server),
                            icon: const Icon(Icons.dns_rounded, size: 16),
                            label: Text(s.playerStreamNotFoundChooseServer),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.25),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () {
                              setState(() {
                                _streamNotFound = false;
                              });
                              _initOnlineStreaming();
                            },
                            icon: const Icon(Icons.refresh_rounded, size: 16),
                            label: Text(s.playerRetry),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.25),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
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
          ],
        ),
      ),
    );
  }

  Widget _buildTopBarIconButton({
    required IconData icon,
    required bool isActive,
    required VoidCallback onTap,
    Color? activeColor,
    Color? inactiveColor,
  }) {
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: TvFocusable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: isActive
                ? AppColors.primary
                : Colors.black.withValues(alpha: 0.5),
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Icon(
              icon,
              size: 19,
              color: isActive
                  ? (activeColor ?? Colors.black)
                  : (inactiveColor ?? Colors.white),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSleepTimerTopBarButton(AppStrings s) {
    final badge = _formatSleepTimerBadge();
    final isActive =
        _activePopup == _PlayerMiniPopup.sleepTimer || badge != null;

    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: TvFocusable(
        onTap: () {
          _resetControlsTimer();
          setState(() {
            if (_isSidePanelOpen) _isSidePanelOpen = false;
            _activePopup = _activePopup == _PlayerMiniPopup.sleepTimer
                ? _PlayerMiniPopup.none
                : _PlayerMiniPopup.sleepTimer;
          });
        },
        borderRadius: BorderRadius.circular(20),
        child: Container(
          height: 38,
          padding: EdgeInsets.symmetric(horizontal: badge != null ? 11 : 9.5),
          decoration: BoxDecoration(
            color: isActive
                ? AppColors.primary
                : Colors.black.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                badge != null
                    ? Icons.bedtime_rounded
                    : Icons.bedtime_outlined,
                size: 18,
                color: isActive ? Colors.black : Colors.white,
              ),
              if (badge != null) ...[
                const SizedBox(width: 5),
                Text(
                  badge,
                  style: TextStyle(
                    color: isActive ? Colors.black : AppColors.primary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWatchPartyTopBarButton(AppStrings s) {
    final wp = ref.watch(watchPartyProvider);
    final isInRoom = wp.isInRoom;
    final isChatOpen = wp.isChatPanelOpen;
    final unreadCount = wp.unreadCount;
    final latestMsg = wp.latestIncomingMessage;
    final isSidePanelActive =
        _isSidePanelOpen && _sidePanelPage == _SidePanelPage.watchParty;
    final isActive = isInRoom ? isChatOpen : isSidePanelActive;

    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          TvFocusable(
            onTap: () {
              _resetControlsTimer();
              if (isInRoom) {
                if (_isSidePanelOpen) _closeSidePanel();
                ref.read(watchPartyProvider.notifier).toggleChatPanel();
              } else {
                if (wp.isChatPanelOpen) {
                  ref.read(watchPartyProvider.notifier).toggleChatPanel(false);
                }
                _toggleSidePanel(_SidePanelPage.watchParty);
              }
            },
            borderRadius: BorderRadius.circular(20),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: isActive
                    ? AppColors.primary
                    : Colors.black.withValues(alpha: 0.5),
                shape: BoxShape.circle,
                border: (isInRoom || isActive)
                    ? Border.all(
                        color: AppColors.primary.withValues(alpha: 0.8),
                        width: 1.5,
                      )
                    : Border.all(
                        color: Colors.white.withValues(alpha: 0.15),
                        width: 1.0,
                      ),
              ),
              child: Center(
                child: Icon(
                  isInRoom ? Iconsax.messages_1 : Iconsax.people,
                  size: 19,
                  color: isActive
                      ? Colors.black
                      : (isInRoom ? AppColors.primary : Colors.white),
                ),
              ),
            ),
          ),

          // Unread Count Badge
          if (!isChatOpen && unreadCount > 0)
            Positioned(
              top: -4,
              right: -4,
              child: IgnorePointer(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                  constraints:
                      const BoxConstraints(minWidth: 18, minHeight: 18),
                  decoration: BoxDecoration(
                    color: Colors.redAccent,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.black, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.redAccent.withValues(alpha: 0.5),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Text(
                      unreadCount > 9 ? '9+' : '$unreadCount',
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // Preview Bubble Below Icon (Auto-dismisses in 8s)
          if (!isChatOpen && latestMsg != null)
            Positioned(
              top: 44,
              right: 0,
              child: _WatchPartyMessagePreviewBubble(
                message: latestMsg,
                onDismiss: () => ref
                    .read(watchPartyProvider.notifier)
                    .clearLatestIncomingMessage(),
                onTap: () {
                  _resetControlsTimer();
                  if (_isSidePanelOpen) _closeSidePanel();
                  ref.read(watchPartyProvider.notifier).toggleChatPanel(true);
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTopBar(AppStrings s) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          TvFocusable(
            onTap: _handleExit,
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.arrow_back_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.title,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (_currentSeason != null && _currentEpisode != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          _formattedEpisodeSubtitle,
                          style: TextStyle(
                            color: AppColors.primary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (!_useNativePlayer) ...[
                        const SizedBox(width: 8),
                        TvFocusable(
                          onTap: _playNextEpisode,
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.skip_next_rounded,
                                  color: Colors.white.withValues(alpha: 0.9),
                                  size: 12,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  s.playerNextEpShort(
                                    (_currentEpisode ?? 1) + 1,
                                  ),
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.9),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
              ],
            ),
          ),

          // 1. Watch Party (Nonton Bareng) Button - Placed immediately to the left of PiP button
          _buildWatchPartyTopBarButton(s),

          // 2. In-App Mini-Player / Native PiP Button
          if (_useNativePlayer && !_isLoading && !_streamNotFound)
            _buildTopBarIconButton(
              icon: Icons.picture_in_picture_alt_rounded,
              isActive: false,
              onTap: _handlePipAction,
            ),

          // 3. Sleep Timer Toggle
          _buildSleepTimerTopBarButton(s),

          // 3b. Scene Bookmark & Cinematic Quote Card Button
          _buildTopBarIconButton(
            icon: Icons.bookmark_add_outlined,
            isActive: false,
            onTap: () => _openSceneBookmarkSheet(s),
          ),

          // 4. Screen Lock Button
          _buildTopBarIconButton(
            icon: _isScreenLocked
                ? Icons.lock_rounded
                : Icons.lock_open_rounded,
            isActive: _isScreenLocked,
            onTap: _lockScreen,
          ),

          // 5. Side Panel Settings & Features Hub Toggle
          _buildTopBarIconButton(
            icon: Iconsax.setting_2,
            isActive: _isSidePanelOpen &&
                _sidePanelPage != _SidePanelPage.info &&
                _sidePanelPage != _SidePanelPage.watchParty,
            onTap: () => _toggleSidePanel(_SidePanelPage.main),
          ),

          // 6. Side Panel Info Hub Toggle
          _buildTopBarIconButton(
            icon: Iconsax.info_circle,
            isActive: _isSidePanelOpen && _sidePanelPage == _SidePanelPage.info,
            onTap: () => _toggleSidePanel(_SidePanelPage.info),
          ),

          if (!kIsWeb &&
              !Platform.environment.containsKey('FLUTTER_TEST') &&
              (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) ...[
            const SizedBox(width: 8),
            Container(
              height: 20,
              width: 1,
              color: Colors.white.withValues(alpha: 0.15),
            ),
            const SizedBox(width: 4),
            _buildTopBarIconButton(
              icon: Icons.remove_rounded,
              isActive: false,
              onTap: () => windowManager.minimize(),
            ),
            _buildTopBarIconButton(
              icon: Icons.crop_square_rounded,
              isActive: false,
              onTap: () async {
                if (await windowManager.isMaximized()) {
                  await windowManager.unmaximize();
                } else {
                  await windowManager.maximize();
                }
              },
            ),
            _buildTopBarIconButton(
              icon: Icons.close_rounded,
              isActive: false,
              onTap: () => windowManager.close(),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final subtitleStyle = ref.watch(subtitleStyleProvider);
    final activeCues = ref.watch(activeSubtitleCuesProvider);

    ref.listen<WatchPartyState>(watchPartyProvider, (prev, next) {
      if (!next.isInRoom) {
        if (_watchPartyHostSyncTimer != null) {
          _watchPartyHostSyncTimer?.cancel();
          _watchPartyHostSyncTimer = null;
        }
        if (prev?.isInRoom == true && prev?.isHost == false) {
          // Guest notification: room closed by host
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                s.tr(
                  'Ruangan Nonton Bersama telah ditutup oleh Host.',
                  'The Watch Party room has been closed by the Host.',
                  'होस्ट द्वारा वॉच पार्टी रूम बंद कर दिया गया है।',
                ),
              ),
              backgroundColor: AppColors.primary,
              duration: const Duration(seconds: 3),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }

      if (next.isInRoom && next.room != null) {
        // Manage Host periodic sync heartbeat timer
        if (next.isHost && _watchPartyHostSyncTimer == null) {
          _startWatchPartyHostSyncTimer();
        } else if (!next.isHost && _watchPartyHostSyncTimer != null) {
          _watchPartyHostSyncTimer?.cancel();
          _watchPartyHostSyncTimer = null;
        }

        final playback = next.room!.playback;
        final prevPlayback = prev?.room?.playback;

        // CRITICAL FIX: Only synchronize video playback when playback state actually
        // changed or upon initial room entry.
        // Chat messages, emoji reactions, unread badges, or member list updates
        // must NEVER re-trigger playback seeks or reset active video position!
        final isInitialSync = prev?.isInRoom != true || prevPlayback == null;
        final hasPlaybackChanged = isInitialSync ||
            prevPlayback.updatedAt != playback.updatedAt ||
            prevPlayback.isPlaying != playback.isPlaying ||
            prevPlayback.positionSeconds != playback.positionSeconds ||
            prevPlayback.action != playback.action;

        if (!hasPlaybackChanged) return;

        // Ignore events triggered by ourselves
        if (playback.updatedBy == next.myName) return;

        // Sync Play / Pause state
        if (playback.isPlaying != _isPlaying && !_isLoading) {
          if (playback.isPlaying) {
            if (_useNativePlayer) {
              _player.play();
            } else {
              _webViewController?.runJavaScript(
                  'var v = document.querySelector("video"); if (v && v.paused) v.play();');
              setState(() {
                _isWebPlaying = true;
                _isPlaying = true;
              });
            }
          } else {
            if (_useNativePlayer) {
              _player.pause();
            } else {
              _webViewController?.runJavaScript(
                  'var v = document.querySelector("video"); if (v && !v.paused) v.pause();');
              setState(() {
                _isWebPlaying = false;
                _isPlaying = false;
              });
            }
          }
        }

        // Sync Seek position with latency compensation & 1.05x Micro-Speed Catch-Up
        final now = DateTime.now().millisecondsSinceEpoch;
        final elapsed = (now - playback.updatedAt) / 1000.0;
        final safeElapsed = elapsed > 0 ? elapsed : 0.0;
        final targetSec = playback.isPlaying
            ? (playback.positionSeconds + safeElapsed)
            : playback.positionSeconds;

        final currentSec = _position.inMilliseconds / 1000.0;
        final driftSec = targetSec - currentSec;
        final isExplicitSeekAction = isInitialSync ||
            playback.action == 'seek' ||
            playback.action == 'forward' ||
            playback.action == 'rewind' ||
            !playback.isPlaying ||
            !_isPlaying;

        if (!_isLoading) {
          if (isExplicitSeekAction) {
            _stopWatchPartyCatchUp();
            if (driftSec.abs() > 1.5) {
              final targetDuration =
                  Duration(milliseconds: (targetSec * 1000).toInt());
              _position = targetDuration;
              _positionNotifier.value = targetDuration;
              if (_useNativePlayer) {
                _player.seek(targetDuration);
              } else {
                _webViewController?.runJavaScript(
                    'var v = document.querySelector("video"); if (v) v.currentTime = $targetSec;');
              }
            }
          } else if (driftSec.abs() > 3.5) {
            // Drift exceeds 3.5s during playback: fall back to immediate hard seek
            _stopWatchPartyCatchUp();
            final targetDuration =
                Duration(milliseconds: (targetSec * 1000).toInt());
            _position = targetDuration;
            _positionNotifier.value = targetDuration;
            if (_useNativePlayer) {
              _player.seek(targetDuration);
            } else {
              _webViewController?.runJavaScript(
                  'var v = document.querySelector("video"); if (v) v.currentTime = $targetSec;');
            }
          } else {
            final catchUpRate =
                PlayerScreen.computeWatchPartyCatchUpRate(driftSec);
            if (catchUpRate != 1.0) {
              _startWatchPartyCatchUp(catchUpRate);
            } else if (driftSec.abs() <= 0.35 && _isWatchPartyCatchUpActive) {
              _stopWatchPartyCatchUp();
            }
          }
        }
      } else {
        _stopWatchPartyCatchUp();
        if (_watchPartyHostSyncTimer != null) {
          _watchPartyHostSyncTimer?.cancel();
          _watchPartyHostSyncTimer = null;
        }
      }
    });

    // Trigger the first-time animated live control tutorial once playback is ready
    if (!_isLoading &&
        !_streamNotFound &&
        !_hasTriggeredAutoTutorial &&
        !_isInNativePip &&
        !_isScreenLocked) {
      _hasTriggeredAutoTutorial = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _maybeShowFirstTimeGestureTutorial();
      });
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        _setNativeAutoPip(false);
        if (_isScreenLocked) {
          _onLockedScreenTap();
          _setNativeAutoPip(true);
          return;
        }
        final wp = ref.read(watchPartyProvider);
        if (wp.isInRoom && wp.isChatPanelOpen) {
          ref.read(watchPartyProvider.notifier).toggleChatPanel(false);
          _setNativeAutoPip(true);
          return;
        }
        if (_isSidePanelOpen) {
          if (_sidePanelPage != _SidePanelPage.main) {
            if (_sidePanelPage == _SidePanelPage.info ||
                _sidePanelPage == _SidePanelPage.watchParty) {
              _closeSidePanel();
            } else {
              _navigateToSidePanelPage(_SidePanelPage.main);
            }
          } else {
            _closeSidePanel();
          }
          _setNativeAutoPip(true);
          return;
        }
        await _handleExit();
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent) {
            final key = event.logicalKey;

            // If Screen Lock is active, intercept keys and show unlock pill
            if (_isScreenLocked) {
              if (key == LogicalKeyboardKey.select ||
                  key == LogicalKeyboardKey.enter ||
                  key == LogicalKeyboardKey.numpadEnter ||
                  key == LogicalKeyboardKey.gameButtonA) {
                if (_showLockedOverlay) {
                  _unlockScreen();
                } else {
                  _onLockedScreenTap();
                }
              } else {
                _onLockedScreenTap();
              }
              return KeyEventResult.handled;
            }

            if (_showGestureTutorial) {
              return KeyEventResult.ignored;
            }

            if (key == LogicalKeyboardKey.escape) {
              if (_activePopup != _PlayerMiniPopup.none) {
                setState(() => _activePopup = _PlayerMiniPopup.none);
                return KeyEventResult.handled;
              }
              if (_isSidePanelOpen) {
                if (_sidePanelPage != _SidePanelPage.main) {
                  if (_sidePanelPage == _SidePanelPage.info ||
                      _sidePanelPage == _SidePanelPage.watchParty) {
                    _closeSidePanel();
                  } else {
                    _navigateToSidePanelPage(_SidePanelPage.main);
                  }
                } else {
                  _closeSidePanel();
                }
              } else if (_isDesktopPlatform && _isDesktopFullScreen) {
                _toggleDesktopFullscreen();
              } else {
                _handleExit();
              }
              return KeyEventResult.handled;
            }

            // Desktop / Global Keyboard Shortcuts: F, M, J, L, K/Space, C, [/]
            if (key == LogicalKeyboardKey.keyF ||
                key == LogicalKeyboardKey.f11) {
              _toggleDesktopFullscreen();
              return KeyEventResult.handled;
            }
            if (key == LogicalKeyboardKey.keyM) {
              _toggleMute();
              return KeyEventResult.handled;
            }
            if (key == LogicalKeyboardKey.space ||
                key == LogicalKeyboardKey.keyK) {
              _togglePlayPause(showHudFeedback: true);
              return KeyEventResult.handled;
            }
            if (key == LogicalKeyboardKey.keyJ) {
              _seekRelative(-10, showHudFeedback: true);
              return KeyEventResult.handled;
            }
            if (key == LogicalKeyboardKey.keyL) {
              _seekRelative(10, showHudFeedback: true);
              return KeyEventResult.handled;
            }
            if (key == LogicalKeyboardKey.keyC) {
              _cycleSubtitleTrack();
              return KeyEventResult.handled;
            }
            if (key == LogicalKeyboardKey.bracketLeft) {
              _adjustPlaybackSpeedStep(-1);
              return KeyEventResult.handled;
            }
            if (key == LogicalKeyboardKey.bracketRight) {
              _adjustPlaybackSpeedStep(1);
              return KeyEventResult.handled;
            }

            // When the side panel, mini popup, loading overlay, or error state is active,
            // let standard D-Pad focus traversal handle arrow and select keys.
            if (_isSidePanelOpen ||
                _activePopup != _PlayerMiniPopup.none ||
                _streamNotFound ||
                _isLoading) {
              return KeyEventResult.ignored;
            }

            // On Desktop (Windows/macOS/Linux), Up/Down arrows adjust volume when no menu is open
            if (_isDesktopPlatform) {
              if (key == LogicalKeyboardKey.arrowUp) {
                _setVolume(_volume + 5.0);
                return KeyEventResult.handled;
              } else if (key == LogicalKeyboardKey.arrowDown) {
                _setVolume(_volume - 5.0);
                return KeyEventResult.handled;
              } else if (key == LogicalKeyboardKey.arrowLeft) {
                _seekRelative(-10, showHudFeedback: true);
                return KeyEventResult.handled;
              } else if (key == LogicalKeyboardKey.arrowRight) {
                _seekRelative(10, showHudFeedback: true);
                return KeyEventResult.handled;
              }
            }

            // When controls are hidden, use Left/Right for quick 10s seek,
            // and Select/Enter/Up/Down to reveal the player controls overlay.
            if (!_showControls) {
              if (key == LogicalKeyboardKey.arrowLeft) {
                _seekRelative(-10, showHudFeedback: true);
                return KeyEventResult.handled;
              } else if (key == LogicalKeyboardKey.arrowRight) {
                _seekRelative(10, showHudFeedback: true);
                return KeyEventResult.handled;
              } else if (key == LogicalKeyboardKey.select ||
                  key == LogicalKeyboardKey.enter ||
                  key == LogicalKeyboardKey.numpadEnter ||
                  key == LogicalKeyboardKey.gameButtonA ||
                  key == LogicalKeyboardKey.arrowUp ||
                  key == LogicalKeyboardKey.arrowDown) {
                setState(() => _showControls = true);
                _resetControlsTimer();
                return KeyEventResult.handled;
              }
            } else {
              // Controls are visible: keep the auto-hide timer alive on D-Pad interaction
              // and allow normal focus traversal across Top Bar, Center, and Bottom Bar controls.
              _resetControlsTimer();
              return KeyEventResult.ignored;
            }
          }
          return KeyEventResult.ignored;
        },
        child: Scaffold(
        backgroundColor: Colors.black,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final totalWidth = constraints.maxWidth;
            final totalHeight = constraints.maxHeight;
            final drawerWidth = (totalWidth * 0.36).clamp(310.0, 390.0);
            final wp = ref.watch(watchPartyProvider);
            final isChatOpen = wp.isInRoom && wp.isChatPanelOpen;
            final isAnyDrawerOpen = _isSidePanelOpen || isChatOpen;
            final activeDrawerWidth = _isSidePanelOpen
                ? drawerWidth
                : (isChatOpen ? 340.0 : 0.0);
            final videoWidth = isAnyDrawerOpen
                ? totalWidth - activeDrawerWidth
                : totalWidth;
            final effectiveFit = isAnyDrawerOpen ? BoxFit.contain : _fitMode;

            return MouseRegion(
              cursor: _isCursorVisible
                  ? SystemMouseCursors.basic
                  : SystemMouseCursors.none,
              onHover: _onMouseHover,
              onEnter: _onMouseEnter,
              onExit: _onMouseExit,
              child: SizedBox(
                width: totalWidth,
                height: totalHeight,
                child: Row(
                children: [
                  // ── 1. Video Player & Controls (Left Container with Animated Width) ──
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeInOutCubic,
                    width: videoWidth,
                    height: totalHeight,
                    child: ClipRect(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // ── 1. Video Layer: Passes all the way through camera cutout / notch ──
                          if (_useNativePlayer)
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _toggleControls,
                              onDoubleTapDown: !_isScreenLocked
                                  ? (details) => _lastDoubleTapLocalX =
                                        details.localPosition.dx
                                  : null,
                              onDoubleTap: !_isScreenLocked
                                  ? (_isDesktopPlatform
                                        ? _toggleDesktopFullscreen
                                        : () => _handleThreeZoneDoubleTap(
                                            videoWidth,
                                          ))
                                  : null,
                              onLongPressStart: _isScreenLocked
                                  ? null
                                  : (_) => _startHold2xSpeed(),
                              onLongPressEnd: _isScreenLocked
                                  ? null
                                  : (_) => _stopHold2xSpeed(),
                              onLongPressCancel: _stopHold2xSpeed,
                              // Vertical swipe gesture on right half of video to adjust volume, left half to adjust brightness
                              onVerticalDragUpdate: _isScreenLocked
                                  ? null
                                  : (details) => _handlePlayerVerticalDrag(
                                        details,
                                        videoWidth,
                                      ),
                              child: Video(
                                controller: _videoController,
                                controls:
                                    NoVideoControls, // Guarantees NO built-in media_kit controls!
                                subtitleViewConfiguration:
                                    const SubtitleViewConfiguration(
                                      visible:
                                          false, // Ensures media_kit never renders its own internal subtitle
                                    ),
                                fit: effectiveFit,
                              ),
                            )
                          else if (_webViewController != null)
                            Stack(
                              fit: StackFit.expand,
                              children: [
                                WebViewWidget(controller: _webViewController!),
                                // Anti-Ad Transparent Touch Shield: Intercepts taps & gestures to prevent triggering web ads!
                                Positioned.fill(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: _toggleControls,
                                    onDoubleTapDown: !_isScreenLocked
                                        ? (details) => _lastDoubleTapLocalX =
                                              details.localPosition.dx
                                        : null,
                                    onDoubleTap: !_isScreenLocked
                                        ? (_isDesktopPlatform
                                              ? _toggleDesktopFullscreen
                                              : () => _handleThreeZoneDoubleTap(
                                                  videoWidth,
                                                ))
                                        : null,
                                    onLongPressStart: _isScreenLocked
                                        ? null
                                        : (_) => _startHold2xSpeed(),
                                    onLongPressEnd: _isScreenLocked
                                        ? null
                                        : (_) => _stopHold2xSpeed(),
                                    onLongPressCancel: _stopHold2xSpeed,
                                    onVerticalDragUpdate: _isScreenLocked
                                        ? null
                                        : (details) =>
                                              _handlePlayerVerticalDrag(
                                                details,
                                                videoWidth,
                                              ),
                                    child: Container(color: Colors.transparent),
                                  ),
                                ),
                              ],
                            )
                          else
                            const SizedBox.shrink(),

                          // ── 1.5 Hold-for-2x Speed Top-Center Badge ──
                          if (_isHolding2x)
                            Positioned(
                              top: 24,
                              left: 0,
                              right: 0,
                              child: IgnorePointer(
                                child: Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(
                                        alpha: 0.78,
                                      ),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: AppColors.primary.withValues(
                                          alpha: 0.6,
                                        ),
                                        width: 1.2,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.fast_forward_rounded,
                                          color: AppColors.primary,
                                          size: 18,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          s.playerHold2xSpeedBadge,
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),

                          // ── 2. Synchronized Custom Subtitles Layer (Direct child of Stack!) ──
                          CustomSubtitleOverlay(
                            cues: activeCues,
                            positionListenable: _positionNotifier,
                            settings: subtitleStyle,
                          ),

                          // ── 3. Quick Volume Indicator HUD Pill ──
                          if (_showVolumeIndicator)
                            Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.75),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: Colors.white24),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _volume == 0
                                          ? Icons.volume_off_rounded
                                          : _volume > 100.0
                                          ? Icons.volume_up_rounded
                                          : Icons.volume_down_rounded,
                                      color: _volume > 100.0
                                          ? AppColors.primary
                                          : Colors.white,
                                      size: 24,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      _volume > 100.0
                                          ? 'Volume: ${_volume.toInt()}% (Boost)'
                                          : 'Volume: ${_volume.toInt()}%',
                                      style: TextStyle(
                                        color: _volume > 100.0
                                            ? AppColors.primary
                                            : Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                          // ── 3.1 Quick Brightness Indicator HUD Pill ──
                          if (_showBrightnessIndicator)
                            Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.75),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: Colors.white24),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _brightness > 0.6
                                          ? Icons.brightness_high_rounded
                                          : (_brightness > 0.3
                                                ? Icons
                                                      .brightness_medium_rounded
                                                : Icons.brightness_low_rounded),
                                      color: AppColors.primary,
                                      size: 24,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      '${s.playerBrightness}: ${(_brightness * 100).round()}%',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                          // ── 4. Minimalist & Elegant Loading Overlay with Media Backdrop Thumbnail ──
                          if (_isLoading)
                            _buildMinimalistLoadingOverlay(s),

                          // Unified center buffering indicator (pure orange spinner, no background box)
                          if (_useNativePlayer &&
                              _isBuffering &&
                              !_isLoading &&
                              !_showGestureTutorial)
                            IgnorePointer(
                              child: Center(
                                child: SizedBox(
                                  width: 52,
                                  height: 52,
                                  child: CircularProgressIndicator(
                                    color: AppColors.primary,
                                    strokeWidth: 3.5,
                                  ),
                                ),
                              ),
                            ),

                          // ── 4b. Stream Not Available (404) Overlay ──
                          if (!_isLoading && _streamNotFound)
                            _buildStreamNotFoundOverlay(s),

                          // ── 5. Cineva Custom Cinema Controls (Unified for Both Native & Web Streams) ──
                          if (!_isLoading &&
                              !_streamNotFound &&
                              !_isScreenLocked &&
                              !_isInNativePip)
                            AnimatedOpacity(
                              opacity: _showControls ? 1.0 : 0.0,
                              duration: const Duration(milliseconds: 200),
                              child: ExcludeFocus(
                                excluding: !_showControls,
                                child: IgnorePointer(
                                  ignoring: !_showControls,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Colors.black.withValues(alpha: 0.85),
                                          Colors.transparent,
                                          Colors.transparent,
                                          Colors.black.withValues(alpha: 0.85),
                                        ],
                                        stops: const [0.0, 0.25, 0.7, 1.0],
                                      ),
                                    ),
                                    child: SafeArea(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          // ── Top Navigation & Quality Bar ──
                                          _buildTopBar(s),

                                          // Explicit interactive center gesture canvas while controls are visible:
                                          // - Single-tap toggles controls cleanly
                                          // - Mobile: 3-zone double-tap (Left -10s, Center Play/Pause, Right +10s)
                                          //   works seamlessly even while controls are visible without hiding them!
                                          // - Windows/Desktop: double-click toggles fullscreen (seek & play/pause remain keyboard-only)
                                          Expanded(
                                            child: GestureDetector(
                                              key: const Key(
                                                'player_controls_overlay_gesture_surface',
                                              ),
                                              behavior: HitTestBehavior.opaque,
                                              onTap: _toggleControls,
                                              onDoubleTapDown: (details) =>
                                                  _lastDoubleTapLocalX =
                                                      details.localPosition.dx,
                                              onDoubleTap: _isDesktopPlatform
                                                  ? _toggleDesktopFullscreen
                                                  : () =>
                                                        _handleThreeZoneDoubleTap(
                                                          videoWidth,
                                                        ),
                                              onLongPressStart: (_) =>
                                                  _startHold2xSpeed(),
                                              onLongPressEnd: (_) =>
                                                  _stopHold2xSpeed(),
                                              onLongPressCancel:
                                                  _stopHold2xSpeed,
                                              onVerticalDragUpdate: (details) =>
                                                  _handlePlayerVerticalDrag(
                                                    details,
                                                    videoWidth,
                                                  ),
                                              child: const SizedBox.expand(),
                                            ),
                                          ),

                                          // ── Bottom Timeline Scrubber ──
                                          Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                              24,
                                              0,
                                              24,
                                              12,
                                            ),
                                            child: ValueListenableBuilder<Duration>(
                                              valueListenable: _positionNotifier,
                                              builder: (ctx, pos, _) {
                                                return Row(
                                                  children: [
                                                    Text(
                                                      _formatDuration(pos),
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                    ),
                                                    Expanded(
                                                       child: LayoutBuilder(
                                                         builder: (context, constraints) {
                                                           final trackWidth = constraints.maxWidth;
                                                           const double trackInset = 14.0;
                                                           final effectiveTrackWidth = math.max(
                                                             1.0,
                                                             trackWidth - (trackInset * 2),
                                                           );

                                                           void handleDesktopHover(double localDx) {
                                                             if (trackWidth <= 0 || _duration.inSeconds <= 0) return;
                                                             _resetControlsTimer();
                                                             final clampedDx = localDx
                                                                 .clamp(
                                                                   trackInset,
                                                                   math.max(trackInset, trackWidth - trackInset),
                                                                 )
                                                                 .toDouble();
                                                             final percent = ((clampedDx - trackInset) / effectiveTrackWidth)
                                                                 .clamp(0.0, 1.0);
                                                             final targetSec = percent * _duration.inSeconds;
                                                             final targetDuration = Duration(seconds: targetSec.round());
                                                             final wasHovering = _isHoveringSeekbar;
                                                             setState(() {
                                                               _isHoveringSeekbar = true;
                                                               _hoverSeekbarX = clampedDx;
                                                               _previewTargetDuration = targetDuration;
                                                             });
                                                             _onSeekPreviewChanged(
                                                               targetDuration,
                                                               immediate: !wasHovering,
                                                             );
                                                           }

                                                           return Stack(
                                                             clipBehavior: Clip.none,
                                                             alignment: Alignment.center,
                                                             children: [
                                                               MouseRegion(
                                                                 key: const Key('player_seekbar_mouse_region'),
                                                                 onEnter: (event) => handleDesktopHover(event.localPosition.dx),
                                                                 onHover: (event) => handleDesktopHover(event.localPosition.dx),
                                                                 onExit: (_) {
                                                                   if (_isHoveringSeekbar) {
                                                                     setState(() => _isHoveringSeekbar = false);
                                                                   }
                                                                   _previewSeekDebounce?.cancel();
                                                                   _lastPreviewSeekTarget = null;
                                                                 },
                                                                 child: SliderTheme(
                                                                   data: SliderTheme.of(context).copyWith(
                                                                     trackHeight: 3.5,
                                                                     thumbShape: const RoundSliderThumbShape(
                                                                       enabledThumbRadius: 6,
                                                                     ),
                                                                     overlayShape: const RoundSliderOverlayShape(
                                                                       overlayRadius: trackInset,
                                                                     ),
                                                                     activeTrackColor: AppColors.primary,
                                                                     inactiveTrackColor: Colors.white24,
                                                                     thumbColor: AppColors.primary,
                                                                   ),
                                                                   child: Slider(
                                                                     key: const Key('player_timeline_slider'),
                                                                     value: _duration.inSeconds > 0
                                                                         ? (_isScrubbingTouch
                                                                             ? _previewTargetDuration.inSeconds
                                                                                 .toDouble()
                                                                                 .clamp(0.0, _duration.inSeconds.toDouble())
                                                                             : pos.inSeconds
                                                                                 .toDouble()
                                                                                 .clamp(0.0, _duration.inSeconds.toDouble()))
                                                                         : 0.0,
                                                                     min: 0.0,
                                                                     max: _duration.inSeconds > 0
                                                                         ? _duration.inSeconds.toDouble()
                                                                         : 1.0,
                                                                     onChangeStart: (v) {
                                                                       _resetControlsTimer();
                                                                       final total = _duration.inSeconds > 0 ? _duration.inSeconds : 1;
                                                                       final percent = (v / total).clamp(0.0, 1.0);
                                                                       final targetDuration = Duration(seconds: v.round());
                                                                       setState(() {
                                                                         _isScrubbingTouch = true;
                                                                         _hoverSeekbarX = trackInset + (percent * effectiveTrackWidth);
                                                                         _previewTargetDuration = targetDuration;
                                                                       });
                                                                       _onSeekPreviewChanged(
                                                                         targetDuration,
                                                                         immediate: true,
                                                                       );
                                                                     },
                                                                     onChanged: (v) {
                                                                       _resetControlsTimer();
                                                                       final total = _duration.inSeconds > 0 ? _duration.inSeconds : 1;
                                                                       final percent = (v / total).clamp(0.0, 1.0);
                                                                       final targetDuration = Duration(seconds: v.round());
                                                                       setState(() {
                                                                         _hoverSeekbarX = trackInset + (percent * effectiveTrackWidth);
                                                                         _previewTargetDuration = targetDuration;
                                                                       });
                                                                       _onSeekPreviewChanged(targetDuration);
                                                                     },
                                                                     onChangeEnd: (v) {
                                                                       _seekTo(v);
                                                                       setState(() {
                                                                         _isScrubbingTouch = false;
                                                                       });
                                                                       _previewSeekDebounce?.cancel();
                                                                       _lastPreviewSeekTarget = null;
                                                                       _resetControlsTimer();
                                                                     },
                                                                   ),
                                                                 ),
                                                               ),
                                                               if ((_isHoveringSeekbar || _isScrubbingTouch) && _duration.inSeconds > 0)
                                                                 TimelineMiniPreviewBubble(
                                                                   targetTime: _previewTargetDuration,
                                                                   currentTime: pos,
                                                                   totalDuration: _duration,
                                                                   backdropUrl: _resolvedPreviewBackdropUrl,
                                                                   title: widget.title,
                                                                   pointerPositionX: _hoverSeekbarX,
                                                                   trackWidth: trackWidth,
                                                                   previewVideoController: _previewVideoController,
                                                                   hasLivePreviewFrame: _previewHasVideoFrame,
                                                                 ),
                                                             ],
                                                           );
                                                         },
                                                       ),
                                                     ),
                                                    Text(
                                                      _formatDuration(_duration),
                                                      style: TextStyle(
                                                        color: AppColors
                                                            .darkTextSecondary,
                                                        fontSize: 12,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 14),
                                                    // Fit mode toggle (cover / contain / fill)
                                                    TvFocusable(
                                                      onTap: _toggleFitMode,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            20,
                                                          ),
                                                      child: Padding(
                                                        padding:
                                                            const EdgeInsets.all(
                                                              8,
                                                            ),
                                                        child: Icon(
                                                          _fitMode ==
                                                                  BoxFit.cover
                                                              ? Icons
                                                                    .fullscreen_rounded
                                                              : Icons
                                                                    .aspect_ratio_rounded,
                                                          color:
                                                              _fitMode ==
                                                                  BoxFit.cover
                                                              ? AppColors.primary
                                                              : Colors.white70,
                                                          size: 22,
                                                        ),
                                                      ),
                                                    ),
                                                    // Desktop Fullscreen toggle button (F / Double-Click)
                                                    if (_isDesktopPlatform) ...[
                                                      const SizedBox(width: 6),
                                                      Tooltip(
                                                        message: _isDesktopFullScreen
                                                            ? s.playerExitFullscreenTooltip
                                                            : s.playerFullscreenTooltip,
                                                        child: TvFocusable(
                                                          onTap:
                                                              _toggleDesktopFullscreen,
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                20,
                                                              ),
                                                          child: Padding(
                                                            padding:
                                                                const EdgeInsets.all(
                                                                  8,
                                                                ),
                                                            child: Icon(
                                                              _isDesktopFullScreen
                                                                  ? Icons
                                                                        .fullscreen_exit_rounded
                                                                  : Icons
                                                                        .open_in_full_rounded,
                                                              color: _isDesktopFullScreen
                                                                  ? AppColors
                                                                        .primary
                                                                  : Colors
                                                                        .white70,
                                                              size: 20,
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                );
                                              },
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),

                          // ── 5.1 3-Zone Double-Tap & Keyboard Seek/Play-Pause HUD Feedback (Rendered ABOVE Controls) ──
                          PlayerDoubleTapFeedbackOverlay(
                            activeZone: _activeDoubleTapZone,
                            accumulatedSeconds: _accumulatedSeekSeconds,
                            isPausedFeedback: _lastDoubleTapPausedState,
                            feedbackNonce: _doubleTapFeedbackNonce,
                          ),

                          // ── 5.2 Screen Lock Overlay (Tap to reveal floating Unlock button) ──
                          if (!_isLoading &&
                              _isScreenLocked &&
                              _showLockedOverlay)
                            Positioned(
                              top: 28,
                              left: 0,
                              right: 0,
                              child: Center(
                                child: AnimatedOpacity(
                                  opacity: _showLockedOverlay ? 1.0 : 0.0,
                                  duration: const Duration(milliseconds: 200),
                                  child: TvFocusable(
                                    onTap: _unlockScreen,
                                    borderRadius: BorderRadius.circular(28),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 18,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(
                                          0xFF14141C,
                                        ).withValues(alpha: 0.9),
                                        borderRadius: BorderRadius.circular(28),
                                        border: Border.all(
                                          color: AppColors.primary.withValues(
                                            alpha: 0.65,
                                          ),
                                          width: 1.4,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: 0.55,
                                            ),
                                            blurRadius: 16,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Iconsax.lock_1,
                                            color: AppColors.primary,
                                            size: 18,
                                          ),
                                          const SizedBox(width: 10),
                                          Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                s.playerScreenLockedBadge,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              Text(
                                                s.playerUnlockTapHint,
                                                style: const TextStyle(
                                                  color: Colors.white70,
                                                  fontSize: 10.5,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),

                          if (!_isLoading &&
                              !_isInNativePip &&
                              !_nextEpisodeButtonVisible &&
                              _skipIntroEval.visible)
                            Positioned(
                              bottom: (_showControls && !_isScreenLocked)
                                  ? 78
                                  : 28,
                              right: 28,
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 260),
                                child: SkipIntroFloatingPill(
                                  key: ValueKey(
                                    'skip_intro_pill_${_skipIntroEval.isCommunity}_${_skipIntroEval.targetPosition.inSeconds}',
                                  ),
                                  evaluation: _skipIntroEval,
                                  s: s,
                                  onSkip: _handleSkipIntroTap,
                                  onDismiss: () {
                                    setState(() {
                                      _skipIntroDismissedForCurrentItem = true;
                                      _skipIntroEval =
                                          SkipIntroEvaluation.hidden;
                                    });
                                  },
                                  onSetTiming: _canContributeSkipIntro
                                      ? () => _openSidePanel(
                                            _SidePanelPage.skipIntroTiming,
                                          )
                                      : null,
                                ),
                              ),
                            ),

                          // ── 5.5 Floating TV Series Next Episode Action (<= 60s remaining & 5s Auto-Play Countdown) ──
                          if (!_isLoading &&
                              !_isInNativePip &&
                              _nextEpisodeButtonVisible &&
                              (_currentSeason != null &&
                                  _currentEpisode != null))
                            Positioned(
                              bottom: (_showControls && !_isScreenLocked)
                                  ? 78
                                  : 28,
                              right: 28,
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 300),
                                child: _buildNextEpisodeCountdownWidget(s),
                              ),
                            ),

                          // ── 6. Compact Semi-Transparent Mini Popups Layer ──
                          if (!_isLoading &&
                              !_isScreenLocked &&
                              !_isInNativePip &&
                              _activePopup != _PlayerMiniPopup.none) ...[
                            // Outside tap dismisser (transparent, non-blocking)
                            Positioned.fill(
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onTap: () {
                                  setState(() {
                                    _activePopup = _PlayerMiniPopup.none;
                                    _isShowingSubtitleSettingsInPopup = false;
                                  });
                                  _resetControlsTimer();
                                },
                              ),
                            ),

                            // The active Mini Popup Card
                            Positioned(
                              top: 54,
                              right: 16,
                              child: switch (_activePopup) {
                                _PlayerMiniPopup.quality =>
                                  _buildQualityMiniPopup(s),
                                _PlayerMiniPopup.volume =>
                                  _buildVolumeMiniPopup(s),
                                _PlayerMiniPopup.subtitle =>
                                  _buildSubtitleMiniPopup(s),
                                _PlayerMiniPopup.subtitleSettings =>
                                  _buildSubtitleSettingsMiniPopup(s),
                                _PlayerMiniPopup.server =>
                                  _buildServerMiniPopup(s),
                                _PlayerMiniPopup.sleepTimer =>
                                  _buildSleepTimerMiniPopup(s),
                                _PlayerMiniPopup.none =>
                                  const SizedBox.shrink(),
                              },
                            ),
                          ],

                          // ── 7. Watch Party Floating Animated Emojis Overlay ──
                          const Positioned.fill(
                            child: WatchPartyFloatingReactions(),
                          ),

                          // ── 8. Watch Party Dynamic Island Notification (When controls are hidden) ──
                          Consumer(
                            builder: (context, ref, _) {
                              final wp = ref.watch(watchPartyProvider);
                              final latestMsg = wp.latestIncomingMessage;
                              final isChatOpen =
                                  wp.isInRoom && wp.isChatPanelOpen;

                              // Only show Dynamic Island when in room, chat is closed, message exists, AND player controls are hidden
                              if (!wp.isInRoom ||
                                  isChatOpen ||
                                  latestMsg == null ||
                                  _showControls) {
                                return const SizedBox.shrink();
                              }

                              return Positioned(
                                top: MediaQuery.of(context).padding.top > 0
                                    ? MediaQuery.of(context).padding.top + 10
                                    : 16,
                                left: 0,
                                right: 0,
                                child: Center(
                                  child: WatchPartyDynamicIsland(
                                    message: latestMsg,
                                    onDismiss: () => ref
                                        .read(watchPartyProvider.notifier)
                                        .clearLatestIncomingMessage(),
                                    onTap: () {
                                      _resetControlsTimer();
                                      if (_isSidePanelOpen) _closeSidePanel();
                                      ref
                                          .read(watchPartyProvider.notifier)
                                          .toggleChatPanel(true);
                                    },
                                  ),
                                ),
                              );
                            },
                          ),

                          // ── 9. Animated 3-Step Live Interactive Control Tutorial Overlay ──
                          if (_showGestureTutorial && !_isInNativePip)
                            Positioned.fill(
                              child: PlayerGestureTutorialOverlay(
                                strings: s,
                                isDesktopMode: _isDesktopPlatform,
                                onComplete: _closeGestureTutorial,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),

                  // ── 2. YouTube-style Right Side Panel ──
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeInOutCubic,
                    width: _isSidePanelOpen ? drawerWidth : 0.0,
                    height: totalHeight,
                    child: ExcludeFocus(
                      excluding: !_isSidePanelOpen,
                      child: IgnorePointer(
                        ignoring: !_isSidePanelOpen,
                        child: ClipRect(
                          child: OverflowBox(
                            minWidth: drawerWidth,
                            maxWidth: drawerWidth,
                            minHeight: totalHeight,
                            maxHeight: totalHeight,
                            alignment: Alignment.topRight,
                            child: _buildSidePanel(s, drawerWidth, totalHeight),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // ── 3. Watch Party Live Chat Right Side Panel ──
                  Consumer(
                    builder: (context, ref, _) {
                      final wp = ref.watch(watchPartyProvider);
                      final isChatOpen = wp.isInRoom && wp.isChatPanelOpen;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeInOutCubic,
                        width: isChatOpen ? 340.0 : 0.0,
                        height: totalHeight,
                        child: ExcludeFocus(
                          excluding: !isChatOpen,
                          child: IgnorePointer(
                            ignoring: !isChatOpen,
                            child: ClipRect(
                              child: OverflowBox(
                                minWidth: 340.0,
                                maxWidth: 340.0,
                                minHeight: totalHeight,
                                maxHeight: totalHeight,
                                alignment: Alignment.topRight,
                                child: isChatOpen
                                    ? WatchPartyChatPanel(
                                        onClose: () => ref
                                            .read(watchPartyProvider.notifier)
                                            .toggleChatPanel(false),
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          );
        },
        ),
      ),
    ),
  );
}
}

/// Floating message preview bubble anchored under the Watch Party top bar icon.
/// Automatically dismisses after 5 seconds or upon tap.
class _WatchPartyMessagePreviewBubble extends StatefulWidget {
  final WatchPartyMessage message;
  final VoidCallback onDismiss;
  final VoidCallback onTap;

  const _WatchPartyMessagePreviewBubble({
    required this.message,
    required this.onDismiss,
    required this.onTap,
  });

  @override
  State<_WatchPartyMessagePreviewBubble> createState() =>
      _WatchPartyMessagePreviewBubbleState();
}

class _WatchPartyMessagePreviewBubbleState
    extends State<_WatchPartyMessagePreviewBubble> {
  Timer? _dismissTimer;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  @override
  void didUpdateWidget(covariant _WatchPartyMessagePreviewBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message.id != widget.message.id) {
      _startTimer();
    }
  }

  void _startTimer() {
    _dismissTimer?.cancel();
    _dismissTimer = Timer(const Duration(seconds: 8), () {
      if (mounted) widget.onDismiss();
    });
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final msg = widget.message;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(14),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 220),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surface.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.6),
                  width: 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.5),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          msg.senderName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: msg.isHost
                                ? const Color(0xFFFFD54F)
                                : AppColors.primary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (msg.isHost) ...[
                        const SizedBox(width: 4),
                        const Text('👑', style: TextStyle(fontSize: 8.5)),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    msg.type == 'emoji' ? (msg.emoji ?? '🔥') : msg.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: msg.type == 'emoji' ? 18 : 11.5,
                      height: 1.25,
                    ),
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
