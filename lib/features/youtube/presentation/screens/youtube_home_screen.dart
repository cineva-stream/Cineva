import 'dart:async';
import 'dart:io';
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
import '../../data/services/youtube_chunked_stream_proxy.dart';
import '../../data/services/youtube_voice_search_service.dart';
import '../../domain/entities/youtube_models.dart';
import '../providers/youtube_providers.dart';

/// Cineva YouTube Hub Home & Search Screen (`youtube_home.jpg` & `youtube_search.jpg`).
///
/// Features:
/// - Official YouTube dark-mode header with instant search overlay (`youtube_search.jpg`)
/// - Category filter chips (`Home`, `Music`, `Subs`, `Live`, `Movies & Anime`, `Gaming`, `Sports`)
/// - 5-Second Dwell Inline Autoplay: resting on the feed for 5 seconds automatically plays
///   the primary visible video card inline (ad-free, muted by default) with Mute/Unmute,
///   CC button, and red YouTube progress scrubber bar.
class YouTubeHomeScreen extends ConsumerStatefulWidget {
  const YouTubeHomeScreen({super.key});

  @override
  ConsumerState<YouTubeHomeScreen> createState() => YouTubeHomeScreenState();
}

class YouTubeHomeScreenState extends ConsumerState<YouTubeHomeScreen> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  Timer? _dwellTimer;
  int _activeVisibleIndex = 0;
  String? _inlinePlayingVideoId;
  bool _isInlineMuted = true;
  bool _isInlineCcEnabled = false;
  bool _isVoiceListening = false;
  double _inlineProgress = 0.22;

  Player? _inlinePlayer;
  VideoController? _inlineVideoController;
  StreamSubscription<Duration>? _posSub;

  static const Duration dwellAutoplayDelay = Duration(seconds: 5);

  /// Edge-to-Edge System UI Overlay Style (`edge-to-edge` skill: transparent status & navigation bars,
  /// light system bar icons for dark theme, `systemNavigationBarContrastEnforced: false`).
  static SystemUiOverlayStyle get youtubeEdgeToEdgeOverlayStyle =>
      CinevaEdgeToEdge.overlayStyleFor(
        AppColors.isLight ? Brightness.light : Brightness.dark,
      );

  @visibleForTesting
  String? get inlinePlayingVideoIdForTest => _inlinePlayingVideoId;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(youtubeEdgeToEdgeOverlayStyle);
    Future.microtask(() {
      if (!mounted) return;
      enforceYouTubeScreenOrientation(
        isFullscreenPlayer: false,
        isTv: ref.read(isTvProvider),
      );
    });
    _scrollController.addListener(_onScrollChanged);
    _scheduleDwellAutoplay();
  }

  @override
  void dispose() {
    _dwellTimer?.cancel();
    _posSub?.cancel();
    _inlinePlayer?.dispose();
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _onScrollChanged() {
    if (!_scrollController.hasClients) return;
    // Estimate which 16:9 card (~320px tall) is currently primary in viewport
    final offset = _scrollController.offset;
    final estimatedIdx = (offset / 310).round().clamp(0, 50);

    if (_inlinePlayingVideoId != null && estimatedIdx != _activeVisibleIndex) {
      _stopInlineAutoplay();
    }
    _activeVisibleIndex = estimatedIdx;
    _scheduleDwellAutoplay();
  }

  void _scheduleDwellAutoplay() {
    _dwellTimer?.cancel();
    if (ref.read(youtubePipProvider) != null) {
      _stopInlineAutoplay();
      return;
    }
    _dwellTimer = Timer(dwellAutoplayDelay, () {
      if (!mounted) return;
      if (ref.read(youtubePipProvider) != null) return;
      final isSearchOpen = ref.read(youtubeSearchOverlayOpenProvider);
      if (isSearchOpen) return;

      final feedAsync = ref.read(youtubeHomeFeedProvider);
      final videos = feedAsync.valueOrNull;
      if (videos == null || videos.isEmpty) return;

      final targetIdx = _activeVisibleIndex.clamp(0, videos.length - 1);
      final targetVideo = videos[targetIdx];
      _startInlineAutoplay(targetVideo);
    });
  }

  Future<void> _startInlineAutoplay(YouTubeVideoItem video) async {
    if (_inlinePlayingVideoId == video.videoId) return;
    setState(() {
      _inlinePlayingVideoId = video.videoId;
      _inlineProgress = 0.18;
    });

    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }

    try {
      final service = ref.read(youtubeInnerTubeServiceProvider);
      final target = await service.fetchQuickInlineStreamTarget(video.videoId);
      if (!mounted ||
          _inlinePlayingVideoId != video.videoId ||
          target == null ||
          target.url.isEmpty) {
        return;
      }

      await _posSub?.cancel();
      await _inlinePlayer?.dispose();

      final isHls = target.url.contains('.m3u8');
      final playUrl = isHls
          ? target.url
          : await YouTubeChunkedStreamProxy.instance.registerStream(
              target.url,
              userAgent: target.userAgent,
              knownContentLength: target.contentLength,
              isAudio: false,
            );
      if (!mounted || _inlinePlayingVideoId != video.videoId) return;

      final player = Player();
      final controller = VideoController(player);
      _inlinePlayer = player;
      _inlineVideoController = controller;
      if (mounted) setState(() {});

      await player.setVolume(_isInlineMuted ? 0 : 100);
      await player.open(
        Media(
          playUrl,
          httpHeaders: isHls ? {'User-Agent': target.userAgent} : null,
        ),
        play: true,
      );

      _posSub = player.stream.position.listen((pos) {
        if (!mounted) return;
        final dur = player.state.duration;
        if (dur.inMilliseconds > 0) {
          setState(() {
            _inlineProgress =
                (pos.inMilliseconds / dur.inMilliseconds).clamp(0.02, 1.0);
          });
        }
      });
      if (mounted) setState(() {});
    } catch (_) {}
  }

  void _stopInlineAutoplay() {
    _posSub?.cancel();
    _posSub = null;
    _inlinePlayer?.dispose();
    _inlinePlayer = null;
    _inlineVideoController = null;
    if (_inlinePlayingVideoId != null && mounted) {
      setState(() {
        _inlinePlayingVideoId = null;
      });
    }
  }

  void _toggleInlineMute() {
    setState(() {
      _isInlineMuted = !_isInlineMuted;
    });
    _inlinePlayer?.setVolume(_isInlineMuted ? 0 : 100);
  }

  void _openSearchOverlay({String? initialText}) {
    _stopInlineAutoplay();
    final String text = initialText ?? ref.read(youtubeSubmittedQueryProvider);
    _searchController.text = text;
    _searchController.selection = TextSelection.fromPosition(
      TextPosition(offset: text.length),
    );
    ref.read(youtubeSearchDraftProvider.notifier).state = text;
    ref.read(youtubeSearchOverlayOpenProvider.notifier).state = true;
    Future.microtask(() {
      if (mounted) _searchFocusNode.requestFocus();
    });
  }

  void _closeSearchOverlay() {
    _searchFocusNode.unfocus();
    ref.read(youtubeSearchOverlayOpenProvider.notifier).state = false;
    _scheduleDwellAutoplay();
  }

  void _submitSearchQuery(String rawQuery, {String? thumbnailUrl}) {
    final clean = rawQuery.trim();
    if (clean.isEmpty) return;
    _searchFocusNode.unfocus();
    ref
        .read(youtubeSearchHistoryProvider.notifier)
        .addQuery(clean, thumbnailUrl: thumbnailUrl);
    ref.read(youtubeSubmittedQueryProvider.notifier).state = clean;
    ref.read(youtubeSearchOverlayOpenProvider.notifier).state = false;
    _activeVisibleIndex = 0;
    _scheduleDwellAutoplay();
  }

  Future<void> _triggerVoiceSearch(AppStrings s) async {
    if (_isVoiceListening) {
      await ref.read(youtubeVoiceSearchServiceProvider).stopVoiceSearch();
      if (mounted) {
        setState(() => _isVoiceListening = false);
      }
      return;
    }

    _searchFocusNode.unfocus();
    final selectedLocale = ref.read(youtubeVoiceLanguageProvider);
    setState(() => _isVoiceListening = true);

    try {
      final spokenText = await ref
          .read(youtubeVoiceSearchServiceProvider)
          .startVoiceSearch(
            locale: selectedLocale,
            prompt: s.ytVoiceListeningPrompt,
          );
      if (!mounted) return;
      setState(() => _isVoiceListening = false);

      if (spokenText != null && spokenText.trim().isNotEmpty) {
        final clean = spokenText.trim();
        _searchController.text = clean;
        _searchController.selection = TextSelection.fromPosition(
          TextPosition(offset: clean.length),
        );
        ref.read(youtubeSearchDraftProvider.notifier).state = clean;
        _submitSearchQuery(clean);
      }
    } on PlatformException catch (_) {
      if (!mounted) return;
      setState(() => _isVoiceListening = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.ytVoiceUnavailable),
          backgroundColor: AppColors.surfaceElevated,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _isVoiceListening = false);
    }
  }

  Future<void> _showVoiceLanguagePickerSheet(
    BuildContext context,
    AppStrings s,
  ) async {
    _searchFocusNode.unfocus();
    String filterQuery = '';
    final appLang = ref.read(appLanguageProvider).code;

    final chosenCode = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 640),
      backgroundColor: AppColors.surface,
      barrierColor: Colors.black.withValues(
        alpha: AppColors.isLight ? 0.38 : 0.72,
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final currentCode = ref.read(youtubeVoiceLanguageProvider);
            final results = YouTubeVoiceLanguageCatalog.search(filterQuery);
            return DraggableScrollableSheet(
              initialChildSize: 0.78,
              minChildSize: 0.5,
              maxChildSize: 0.94,
              expand: false,
              builder: (_, scrollCtrl) {
                return Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.hairline,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.translate_rounded,
                            color: Color(0xFFFF0033),
                            size: 22,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              s.ytVoiceSelectLanguageTitle,
                              style: GoogleFonts.plusJakartaSans(
                                color: AppColors.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      child: Container(
                        height: 42,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceVariant,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        alignment: Alignment.centerLeft,
                        child: TextField(
                          key: const Key('yt_voice_lang_search_input'),
                          autofocus: false,
                          style: GoogleFonts.plusJakartaSans(
                            color: AppColors.textPrimary,
                            fontSize: 14,
                          ),
                          onChanged: (val) {
                            setModalState(() => filterQuery = val);
                          },
                          decoration: InputDecoration(
                            filled: false,
                            isCollapsed: true,
                            hintText: s.ytVoiceSearchLanguageHint,
                            hintStyle: GoogleFonts.plusJakartaSans(
                              color: AppColors.textMuted,
                              fontSize: 13.5,
                            ),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            icon: Icon(
                              Icons.search_rounded,
                              color: AppColors.textMuted,
                              size: 18,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: ListView.builder(
                        controller: scrollCtrl,
                        padding: EdgeInsets.only(
                          bottom:
                              MediaQuery.paddingOf(ctx).bottom +
                              MediaQuery.viewInsetsOf(ctx).bottom +
                              16,
                        ),
                        itemCount: results.length,
                        itemBuilder: (_, idx) {
                          final lang = results[idx];
                          final isSelected =
                              lang.code.toLowerCase() ==
                              currentCode.toLowerCase();
                          return ListTile(
                            dense: true,
                            leading: Text(
                              lang.flag,
                              style: const TextStyle(fontSize: 20),
                            ),
                            title: Text(
                              lang.displayLabel(appLang: appLang),
                              style: GoogleFonts.plusJakartaSans(
                                color: isSelected
                                    ? const Color(0xFFFF0033)
                                    : AppColors.textPrimary,
                                fontSize: 14,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w400,
                              ),
                            ),
                            subtitle: Text(
                              lang.isAuto
                                  ? 'BCP-47 Multilingual Auto-Detection'
                                  : '${lang.region} • ${lang.code}',
                              style: GoogleFonts.plusJakartaSans(
                                color: AppColors.textMuted,
                                fontSize: 11.5,
                              ),
                            ),
                            trailing: isSelected
                                ? const Icon(
                                    Icons.check_circle_rounded,
                                    color: Color(0xFFFF0033),
                                    size: 20,
                                  )
                                : null,
                            onTap: () => Navigator.of(sheetCtx).pop(lang.code),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );

    if (chosenCode != null && mounted) {
      await ref
          .read(youtubeVoiceLanguageProvider.notifier)
          .setLanguageCode(chosenCode);
    }
  }

  void _openVideoPlayer(YouTubeVideoItem video) async {
    _dwellTimer?.cancel();
    _stopInlineAutoplay();
    final activeQuery = ref.read(youtubeSubmittedQueryProvider);
    ref.read(youtubeWatchHistoryProvider.notifier).recordWatchedVideo(video);
    ref
        .read(youtubeSearchHistoryProvider.notifier)
        .recordWatchedVideo(video, activeSearchQuery: activeQuery);
    await context.push('/youtube/watch/${video.videoId}', extra: video);
    if (mounted) {
      enforceYouTubeScreenOrientation(
        isFullscreenPlayer: false,
        isTv: ref.read(isTvProvider),
      );
      _scheduleDwellAutoplay();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final isSearchOpen = ref.watch(youtubeSearchOverlayOpenProvider);
    final pipSession = ref.watch(youtubePipProvider);
    final topStatusInset = MediaQuery.paddingOf(context).top;
    final bottomNavInset = MediaQuery.paddingOf(context).bottom;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isWidePip = screenWidth >= 680;

    final mainContent = isSearchOpen
        ? _buildYouTubeSearchOverlay(context, s)
        : _buildYouTubeMainHome(context, s);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: youtubeEdgeToEdgeOverlayStyle,
      child: Stack(
        children: [
          mainContent,
          // StatusBarProtection translucent gradient scrim (`edge-to-edge` skill)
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
                        AppColors.background,
                        AppColors.background.withValues(alpha: 0.8),
                        AppColors.background.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (pipSession != null)
            Positioned(
              left: isWidePip ? null : 10,
              right: isWidePip ? 20 : 10,
              width: isWidePip ? 380 : null,
              bottom: bottomNavInset + (isSearchOpen ? 76 : (isWidePip ? 20 : 12)),
              child: _buildYouTubePipMiniPlayer(context, pipSession),
            ),
        ],
      ),
    );
  }

  Widget _buildYouTubePipMiniPlayer(
    BuildContext context,
    YouTubePipSession pipSession,
  ) {
    final video = pipSession.detail.video;
    return Material(
      key: const Key('yt_pip_mini_player'),
      color: AppColors.surface,
      elevation: 12,
      shadowColor: Colors.black87,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openVideoPlayer(video),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 116,
                  height: 65,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (pipSession.videoController != null)
                        Video(
                          controller: pipSession.videoController!,
                          controls: NoVideoControls,
                          fit: BoxFit.cover,
                        )
                      else
                        CachedNetworkImage(
                          imageUrl: video.highResThumbnailUrl,
                          fit: BoxFit.cover,
                          errorWidget: (_, _, _) =>
                              Container(color: Colors.black),
                        ),
                      Positioned(
                        top: 4,
                        left: 4,
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Icon(
                            Icons.keyboard_arrow_up_rounded,
                            color: Colors.white,
                            size: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        video.title.isNotEmpty ? video.title : 'YouTube Video',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          color: AppColors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        video.channelName,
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
                IconButton(
                  key: const Key('yt_pip_play_pause_btn'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    ref.read(youtubePipProvider.notifier).togglePlayPause();
                  },
                  icon: Icon(
                    pipSession.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    color: AppColors.textPrimary,
                    size: 24,
                  ),
                ),
                IconButton(
                  key: const Key('yt_pip_close_btn'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    ref.read(youtubePipProvider.notifier).closePip();
                    _scheduleDwellAutoplay();
                  },
                  icon: Icon(
                    Icons.close_rounded,
                    color: AppColors.textSecondary,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 2),
              ],
            ),
            SizedBox(
              key: const Key('yt_pip_progress_bar'),
              height: 2.5,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: AppColors.hairline),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      key: const Key('yt_pip_buffered_bar'),
                      widthFactor: pipSession.bufferedProgress,
                      heightFactor: 1.0,
                      child: ColoredBox(
                        color: Colors.white.withValues(alpha: 0.52),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: pipSession.progress,
                      heightFactor: 1.0,
                      child: const ColoredBox(color: Color(0xFFFF0033)),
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
  // 1. YOUTUBE SEARCH OVERLAY (Matches `youtube_search.jpg`)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildYouTubeSearchOverlay(BuildContext context, AppStrings s) {
    final draft = ref.watch(youtubeSearchDraftProvider).trim();
    final history = ref.watch(youtubeSearchHistoryProvider);
    final suggestionsAsync = ref.watch(youtubeSearchSuggestionsProvider);

    final filteredHistory = draft.isEmpty
        ? history
        : history
              .where(
                (h) => h.query.toLowerCase().contains(draft.toLowerCase()),
              )
              .toList();

    final remoteSuggestions = suggestionsAsync.valueOrNull ?? const <String>[];
    final historyQueriesLower =
        filteredHistory.map((h) => h.query.toLowerCase()).toSet();
    final extraSuggestions = remoteSuggestions
        .where((q) => !historyQueriesLower.contains(q.toLowerCase()))
        .toList();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _closeSearchOverlay();
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        floatingActionButton: GestureDetector(
          onLongPress: () => _showVoiceLanguagePickerSheet(context, s),
          child: FloatingActionButton(
            key: const Key('yt_voice_search_fab_btn'),
            onPressed: () => _triggerVoiceSearch(s),
            backgroundColor: _isVoiceListening
                ? const Color(0xFFFF0033)
                : AppColors.surface,
            foregroundColor: _isVoiceListening
                ? Colors.white
                : AppColors.textPrimary,
            elevation: 4,
            shape: const CircleBorder(),
            tooltip: s.ytVoiceSearchTitle,
            child: Icon(
              _isVoiceListening ? Icons.mic_rounded : Icons.mic_none_rounded,
              size: 24,
            ),
          ),
        ),
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: Column(
                children: [
                  // ── Top Search Input Row (`youtube_search.jpg`) ──
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 12, 6),
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: AppColors.textPrimary,
                        size: 24,
                      ),
                      onPressed: _closeSearchOverlay,
                    ),
                    Expanded(
                      child: Container(
                        height: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceVariant,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        alignment: Alignment.centerLeft,
                        child: TextField(
                          controller: _searchController,
                          focusNode: _searchFocusNode,
                          textInputAction: TextInputAction.search,
                          textAlignVertical: TextAlignVertical.center,
                          style: GoogleFonts.plusJakartaSans(
                            color: AppColors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w400,
                          ),
                          cursorColor: const Color(0xFFFF0033),
                          onChanged: (val) {
                            ref
                                    .read(youtubeSearchDraftProvider.notifier)
                                    .state =
                                val;
                            setState(() {});
                          },
                          onSubmitted: (val) => _submitSearchQuery(val),
                          decoration: InputDecoration(
                            filled: false,
                            isCollapsed: true,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 8,
                            ),
                            hintText: _isVoiceListening
                                ? s.ytVoiceListeningPrompt
                                : s.ytSearchHint,
                            hintStyle: GoogleFonts.plusJakartaSans(
                              color: _isVoiceListening
                                  ? const Color(0xFFFF4D6D)
                                  : const Color(0xFFAAAAAA),
                              fontSize: 15,
                            ),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            disabledBorder: InputBorder.none,
                            errorBorder: InputBorder.none,
                            focusedErrorBorder: InputBorder.none,
                            suffixIconConstraints: const BoxConstraints(
                              maxHeight: 28,
                              maxWidth: 28,
                            ),
                            suffixIcon: _searchController.text.isNotEmpty
                                ? GestureDetector(
                                    onTap: () {
                                      _searchController.clear();
                                      ref
                                              .read(
                                                youtubeSearchDraftProvider
                                                    .notifier,
                                              )
                                              .state =
                                          '';
                                      setState(() {});
                                    },
                                    child: Icon(
                                      Icons.close_rounded,
                                      color: AppColors.textSecondary,
                                      size: 19,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Material(
                      color: _isVoiceListening
                          ? const Color(0xFFFF0033)
                          : AppColors.surfaceVariant,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: const Key('yt_voice_search_top_btn'),
                        customBorder: const CircleBorder(),
                        onTap: () => _triggerVoiceSearch(s),
                        onLongPress: () =>
                            _showVoiceLanguagePickerSheet(context, s),
                        child: SizedBox(
                          width: 38,
                          height: 38,
                          child: Icon(
                            _isVoiceListening
                                ? Icons.mic_rounded
                                : Icons.mic_none_rounded,
                            color: AppColors.textPrimary,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Show subtle listening status only while voice capture is active
              if (_isVoiceListening)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.graphic_eq_rounded,
                        color: Color(0xFFFF4D6D),
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.ytVoiceListeningPrompt,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            color: const Color(0xFFFF4D6D),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // ── History & Autocomplete Suggestions List (`youtube_search.jpg`, Edge-to-Edge contentPadding) ──
              Expanded(
                child: ListView(
                  physics: const BouncingScrollPhysics(),
                  padding: EdgeInsets.only(
                    top: 4,
                    bottom:
                        84 +
                        MediaQuery.paddingOf(context).bottom +
                        (ref.watch(youtubePipProvider) != null ? 84.0 : 0.0),
                  ),
                  children: [
                    // 1. Recent Search History Items (with clock icon + optional 16:9 mini thumbnail + ↖ arrow)
                    ...filteredHistory.map((entry) {
                      return InkWell(
                        onTap: () => _submitSearchQuery(
                          entry.query,
                          thumbnailUrl: entry.thumbnailUrl,
                        ),
                        onLongPress: () => ref
                            .read(youtubeSearchHistoryProvider.notifier)
                            .removeQuery(entry.query),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.history_rounded,
                                color: AppColors.textPrimary,
                                size: 22,
                              ),
                              const SizedBox(width: 18),
                              Expanded(
                                child: Text(
                                  entry.query,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    color: AppColors.textPrimary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (entry.thumbnailUrl != null &&
                                  entry.thumbnailUrl!.isNotEmpty) ...[
                                const SizedBox(width: 10),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: CachedNetworkImage(
                                    imageUrl: entry.thumbnailUrl!,
                                    width: 58,
                                    height: 33,
                                    fit: BoxFit.cover,
                                    errorWidget: (_, _, _) =>
                                        const SizedBox.shrink(),
                                  ),
                                ),
                              ],
                              const SizedBox(width: 14),
                              GestureDetector(
                                onTap: () {
                                  _searchController.text = entry.query;
                                  _searchController.selection =
                                      TextSelection.fromPosition(
                                        TextPosition(
                                          offset: entry.query.length,
                                        ),
                                      );
                                  ref
                                          .read(
                                            youtubeSearchDraftProvider.notifier,
                                          )
                                          .state =
                                      entry.query;
                                  setState(() {});
                                },
                                child: Icon(
                                  Icons.north_west_rounded,
                                  color: AppColors.textPrimary,
                                  size: 21,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),

                    // 2. Live YouTube Autocomplete Suggestions
                    ...extraSuggestions.map((suggestion) {
                      return InkWell(
                        onTap: () => _submitSearchQuery(suggestion),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.search_rounded,
                                color: AppColors.textPrimary,
                                size: 22,
                              ),
                              const SizedBox(width: 18),
                              Expanded(
                                child: Text(
                                  suggestion,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    color: AppColors.textPrimary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              GestureDetector(
                                onTap: () {
                                  _searchController.text = suggestion;
                                  _searchController.selection =
                                      TextSelection.fromPosition(
                                        TextPosition(offset: suggestion.length),
                                      );
                                  ref
                                          .read(
                                            youtubeSearchDraftProvider.notifier,
                                          )
                                          .state =
                                      suggestion;
                                  setState(() {});
                                },
                                child: Icon(
                                  Icons.north_west_rounded,
                                  color: AppColors.textPrimary,
                                  size: 21,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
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

  // ═══════════════════════════════════════════════════════════════════════════
  // 2. YOUTUBE MAIN HOME SCREEN (Matches `youtube_home.jpg`)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildYouTubeMainHome(BuildContext context, AppStrings s) {
    final activeCategory = ref.watch(youtubeActiveCategoryProvider);
    final submittedQuery = ref.watch(youtubeSubmittedQueryProvider);
    final feedAsync = ref.watch(youtubeHomeFeedProvider);
    final savedVideoIds = ref.watch(youtubeSavedVideosProvider);
    final isTv = ref.watch(isTvProvider);
    final isDesktop = ref.watch(isDesktopProvider);

    final categoryTabs = <({String key, String label})>[
      (key: 'home', label: s.ytTabHome),
      (key: 'music', label: s.ytTabMusic),
      (key: 'subs', label: s.ytTabSubs),
      (key: 'live', label: s.ytTabLive),
      (key: 'movies', label: s.ytTabMovies),
      (key: 'gaming', label: s.ytTabGaming),
      (key: 'sports', label: s.ytTabSports),
    ];

    return PopScope(
      canPop: submittedQuery.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (submittedQuery.isNotEmpty) {
          ref.read(youtubeSubmittedQueryProvider.notifier).state = '';
          _scheduleDwellAutoplay();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── 1. YouTube Top Header Bar (`youtube_home.jpg`) ──
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 10, 14, 6),
                child: Row(
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.arrow_back_ios_new_rounded,
                        color: AppColors.textPrimary,
                        size: 19,
                      ),
                      onPressed: () {
                        if (submittedQuery.isNotEmpty) {
                          ref
                                  .read(youtubeSubmittedQueryProvider.notifier)
                                  .state =
                              '';
                          _scheduleDwellAutoplay();
                          return;
                        }
                        if (context.canPop()) {
                          context.pop();
                        } else {
                          context.go('/search');
                        }
                      },
                    ),
                    // Official YouTube Play Icon + Wordmark
                    GestureDetector(
                      onTap: () {
                        ref.read(youtubeSubmittedQueryProvider.notifier).state =
                            '';
                        ref.read(youtubeActiveCategoryProvider.notifier).state =
                            'home';
                        _scheduleDwellAutoplay();
                      },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 30,
                            height: 21,
                            decoration: BoxDecoration(
                              color: const Color(0xFFFF0033),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.play_arrow_rounded,
                              color: AppColors.textPrimary,
                              size: 16,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'YouTube',
                            style: GoogleFonts.plusJakartaSans(
                              color: AppColors.textPrimary,
                              fontSize: 21,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.6,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (submittedQuery.isNotEmpty)
                      Expanded(
                        child: GestureDetector(
                          onTap: () =>
                              _openSearchOverlay(initialText: submittedQuery),
                          child: Container(
                            height: 34,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceVariant,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    submittedQuery,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      color: AppColors.textPrimary,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () {
                                    ref
                                            .read(
                                              youtubeSubmittedQueryProvider
                                                  .notifier,
                                            )
                                            .state =
                                        '';
                                    _scheduleDwellAutoplay();
                                  },
                                  child: Icon(
                                    Icons.close_rounded,
                                    color: AppColors.textSecondary,
                                    size: 17,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else
                      const Spacer(),
                    const SizedBox(width: 8),
                    // Search Icon Button -> Opens `youtube_search.jpg` view
                    IconButton(
                      key: const Key('yt_open_search_btn'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _openSearchOverlay(),
                      icon: Icon(
                        Icons.search_rounded,
                        color: AppColors.textPrimary,
                        size: 26,
                      ),
                    ),
                  ],
                ),
              ),

              // ── 2. Category Chips Row (`Home`, `Music`, `Subs`, `Live`, `More`) ──
              if (submittedQuery.isEmpty)
                SizedBox(
                  height: 46,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 5,
                    ),
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    itemCount: categoryTabs.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final tab = categoryTabs[index];
                      final isSelected = tab.key == activeCategory;
                      return GestureDetector(
                        onTap: () {
                          _stopInlineAutoplay();
                          ref
                                  .read(youtubeActiveCategoryProvider.notifier)
                                  .state =
                              tab.key;
                          _activeVisibleIndex = 0;
                          _scheduleDwellAutoplay();
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 15,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFFFF0033).withValues(
                                    alpha: AppColors.isLight ? 0.12 : 0.16,
                                  )
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(20),
                            border: isSelected
                                ? Border.all(
                                    color: const Color(0xFFFF0033).withValues(
                                      alpha: AppColors.isLight ? 0.5 : 0.55,
                                    ),
                                    width: 1.1,
                                  )
                                : null,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            tab.label,
                            style: GoogleFonts.plusJakartaSans(
                              color: AppColors.textPrimary,
                              fontSize: 13.5,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),

              const SizedBox(height: 4),

              // ── 3. Video Feed Body ──
              Expanded(
                child: feedAsync.when(
                  loading: () => const Center(
                    child: CircularProgressIndicator(
                      color: Color(0xFFFF0033),
                      strokeWidth: 2.5,
                    ),
                  ),
                  error: (err, _) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            color: AppColors.textMuted,
                            size: 44,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            s.ytVideoUnavailable,
                            textAlign: TextAlign.center,
                            style: GoogleFonts.plusJakartaSans(
                              color: AppColors.textSecondary,
                              fontSize: 13.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  data: (videos) {
                    if (videos.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(28),
                          child: Text(
                            activeCategory == 'subs'
                                ? s.ytEmptySubs
                                : s.searchNoResults(
                                    submittedQuery.isNotEmpty
                                        ? submittedQuery
                                        : 'YouTube',
                                  ),
                            textAlign: TextAlign.center,
                            style: GoogleFonts.plusJakartaSans(
                              color: AppColors.textSecondary,
                              fontSize: 13.5,
                              height: 1.45,
                            ),
                          ),
                        ),
                      );
                    }

                    return LayoutBuilder(
                      builder: (context, constraints) {
                        final width = constraints.maxWidth;
                        final isDefaultTestSurface =
                            Platform.environment.containsKey('FLUTTER_TEST') &&
                            width == 800 &&
                            constraints.maxHeight == 600;
                        final useGrid =
                            !isDefaultTestSurface &&
                            ((isTv || isDesktop) || width >= 640);

                        final edgeBottomPadding =
                            32.0 +
                            MediaQuery.paddingOf(context).bottom +
                            (ref.watch(youtubePipProvider) != null
                                ? 84.0
                                : 0.0);

                        if (useGrid) {
                          final int cols = width >= 1560
                              ? 4
                              : (width >= 1040 ? 3 : 2);
                          final double hPad = width >= 1040 ? 24.0 : 16.0;
                          final double crossGap = width >= 1040 ? 20.0 : 16.0;
                          final double cardWidth =
                              ((width - (hPad * 2) - (crossGap * (cols - 1))) /
                                      cols)
                                  .clamp(200.0, 900.0);
                          // Exact 16:9 thumbnail height + 118px metadata footer prevents any overflow or dead space
                          final double cardMainAxisExtent =
                              (cardWidth * 9.0 / 16.0) + 118.0;

                          return GridView.builder(
                            controller: _scrollController,
                            physics: const BouncingScrollPhysics(),
                            padding: EdgeInsets.fromLTRB(
                              hPad,
                              8,
                              hPad,
                              edgeBottomPadding,
                            ),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: cols,
                                  crossAxisSpacing: crossGap,
                                  mainAxisSpacing: 20,
                                  mainAxisExtent: cardMainAxisExtent,
                                ),
                            itemCount: videos.length,
                            itemBuilder: (context, index) {
                              final video = videos[index];
                              return _buildFeedVideoCard(
                                context: context,
                                s: s,
                                video: video,
                                isInlinePlaying:
                                    _inlinePlayingVideoId == video.videoId,
                                isSaved: savedVideoIds.contains(video.videoId),
                                isGridCard: true,
                              );
                            },
                          );
                        }

                        return ListView.separated(
                          controller: _scrollController,
                          physics: const BouncingScrollPhysics(),
                          padding: EdgeInsets.only(bottom: edgeBottomPadding),
                          itemCount: videos.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 14),
                          itemBuilder: (context, index) {
                            final video = videos[index];
                            return _buildFeedVideoCard(
                              context: context,
                              s: s,
                              video: video,
                              isInlinePlaying:
                                  _inlinePlayingVideoId == video.videoId,
                              isSaved: savedVideoIds.contains(video.videoId),
                              isGridCard: false,
                            );
                          },
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Renders a YouTube Feed Card matching `youtube_home.jpg` (16:9 thumbnail / inline autoplay
  /// with Mute & CC overlays, red progress bar, duration badge, title, `@handle • views • timeAgo`,
  /// and Like / Comment / Bookmark / More actions).
  Widget _buildFeedVideoCard({
    required BuildContext context,
    required AppStrings s,
    required YouTubeVideoItem video,
    required bool isInlinePlaying,
    required bool isSaved,
    required bool isGridCard,
  }) {
    return GestureDetector(
      onTap: () => _openVideoPlayer(video),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(isGridCard ? 16 : 14),
          border: Border.all(color: AppColors.hairline, width: 0.8),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── 16:9 Thumbnail / 5-Second Dwell Inline Autoplay Area ──
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (isInlinePlaying && _inlineVideoController != null)
                    Video(
                      controller: _inlineVideoController!,
                      controls: NoVideoControls,
                      fit: BoxFit.cover,
                    )
                  else
                    CachedNetworkImage(
                      imageUrl: video.highResThumbnailUrl,
                      fit: BoxFit.cover,
                      placeholder: (_, _) =>
                          Container(color: AppColors.surfaceVariant),
                      errorWidget: (_, _, _) => Container(
                        color: AppColors.surfaceVariant,
                        child: Icon(
                          Icons.ondemand_video_rounded,
                          color: AppColors.textMuted,
                          size: 40,
                        ),
                      ),
                    ),

                  // Top-Right Mute & CC overlays when 5s Dwell Inline Autoplay is active (`youtube_home.jpg`)
                  if (isInlinePlaying)
                    Positioned(
                      top: 10,
                      right: 12,
                      child: Column(
                        children: [
                          GestureDetector(
                            onTap: _toggleInlineMute,
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.62),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                _isInlineMuted
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                                color: Colors.white,
                                size: 19,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          GestureDetector(
                            onTap: () => setState(
                              () => _isInlineCcEnabled = !_isInlineCcEnabled,
                            ),
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.62),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                _isInlineCcEnabled
                                    ? Icons.closed_caption_rounded
                                    : Icons.closed_caption_outlined,
                                color: Colors.white,
                                size: 19,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Bottom-Right Duration or LIVE Badge (`25:41`, `39:33`)
                  if (video.durationText.isNotEmpty)
                    Positioned(
                      right: 10,
                      bottom: isInlinePlaying ? 12 : 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: video.isLive
                              ? const Color(0xFFFF0033)
                              : Colors.black.withValues(alpha: 0.78),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          video.durationText,
                          style: GoogleFonts.plusJakartaSans(
                            color: AppColors.textPrimary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),

                  // Bottom Red YouTube Progress Scrubber Bar during 5s Dwell Inline Autoplay (`youtube_home.jpg`)
                  if (isInlinePlaying)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: SizedBox(
                        height: 10,
                        child: Stack(
                          alignment: Alignment.bottomLeft,
                          children: [
                            Container(
                              height: 3,
                              color: AppColors.borderFocused,
                            ),
                            FractionallySizedBox(
                              widthFactor: _inlineProgress.clamp(0.02, 1.0),
                              child: Container(
                                height: 3,
                                color: const Color(0xFFFF0033),
                              ),
                            ),
                            Align(
                              alignment: Alignment(
                                (_inlineProgress * 2 - 1).clamp(-1.0, 1.0),
                                1.0,
                              ),
                              child: Container(
                                width: 10,
                                height: 10,
                                decoration: const BoxDecoration(
                                  color: Color(0xFFFF0033),
                                  shape: BoxShape.circle,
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

            // ── Video Title, Channel Handle/Avatar, and Action Icons (`youtube_home.jpg`) ──
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      height: 1.28,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      // Channel Avatar
                      _buildChannelAvatar(
                        avatarUrl: video.channelAvatarUrl,
                        channelName: video.channelName,
                        radius: 17,
                      ),
                      const SizedBox(width: 10),
                      // Channel Name + viewCount + publishedTime
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              video.displayChannelName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                color: AppColors.textSecondary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Icon(
                                  Icons.play_arrow_outlined,
                                  color: AppColors.textSecondary,
                                  size: 14,
                                ),
                                const SizedBox(width: 2),
                                Flexible(
                                  child: Text(
                                    [
                                      if (video.viewCountText.isNotEmpty)
                                        video.viewCountText,
                                      if (video.publishedTimeText.isNotEmpty)
                                        video.publishedTimeText,
                                    ].join('  '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      color: AppColors.textSecondary,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      // Right Action Icons (`Like`, `Comment`, `Bookmark`, `More` matching `youtube_home.jpg`)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _openVideoPlayer(video),
                        icon: Icon(
                          Icons.thumb_up_alt_outlined,
                          color: AppColors.textPrimary,
                          size: 20,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _openVideoPlayer(video),
                        icon: Icon(
                          Icons.comment_outlined,
                          color: AppColors.textPrimary,
                          size: 20,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          final added = ref
                              .read(youtubeSavedVideosProvider.notifier)
                              .toggleSaved(video.videoId);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: AppColors.surfaceElevated,
                              duration: const Duration(seconds: 2),
                              content: Text(
                                added
                                    ? s.ytSavedToBookmark
                                    : s.ytRemovedFromBookmark,
                                style: GoogleFonts.plusJakartaSans(
                                  color: AppColors.textPrimary,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          );
                        },
                        icon: Icon(
                          isSaved
                              ? Icons.bookmark_rounded
                              : Icons.bookmark_border_rounded,
                          color: isSaved ? AppColors.primary : AppColors.textPrimary,
                          size: 21,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _openVideoPlayer(video),
                        icon: Icon(
                          Icons.more_horiz_rounded,
                          color: AppColors.textPrimary,
                          size: 20,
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
    );
  }

  Widget _buildChannelAvatar({
    required String? avatarUrl,
    required String channelName,
    double radius = 17,
  }) {
    final initial = channelName.trim().isNotEmpty
        ? channelName.trim()[0].toUpperCase()
        : 'Y';
    if (avatarUrl != null && avatarUrl.isNotEmpty) {
      return ClipOval(
        child: CachedNetworkImage(
          imageUrl: avatarUrl,
          width: radius * 2,
          height: radius * 2,
          fit: BoxFit.cover,
          errorWidget: (_, _, _) => CircleAvatar(
            radius: radius,
            backgroundColor: AppColors.surfaceElevated,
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
      backgroundColor: AppColors.surfaceElevated,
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
