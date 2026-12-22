import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../../core/localization/app_strings.dart';
import '../../data/services/story_audio_controller.dart';
import '../../data/services/story_share_service.dart';
import '../../domain/models/cineva_story_models.dart';
import '../providers/cineva_story_provider.dart';
import '../widgets/story_ambient_background.dart';
import '../widgets/story_empty_preview_sheet.dart';
import '../widgets/story_slides.dart';

/// Full-screen Interactive Animated Cineva Story player (Spotify Wrapped style).
///
/// - **Mobile**: Full-screen vertical 9:16 canvas, tap left/right to navigate,
///   long-press to pause progress & music, swipe down to close.
/// - **Windows / Widescreen**: Centered 9:16 vertical canvas framed by a
///   reactive blurred ambient backdrop, hover side arrows, and full keyboard
///   shortcuts (`←` / `→`, `Space`, `M`, `Esc`).
/// - **Shareable**: Every slide + the final Summary Card captures cleanly at 3x
///   resolution via a dedicated [RepaintBoundary] free of chrome/controls.
class CinevaStoryScreen extends ConsumerStatefulWidget {
  final StoryPeriod initialPeriod;

  /// Optional test hook to inject a deterministic [CinevaStoryData].
  final CinevaStoryData? storyDataOverride;

  /// Allows disabling native ambient audio during headless widget tests.
  final bool enableAudio;

  const CinevaStoryScreen({
    super.key,
    this.initialPeriod = StoryPeriod.allTime,
    this.storyDataOverride,
    this.enableAudio = true,
  });

  @override
  ConsumerState<CinevaStoryScreen> createState() => _CinevaStoryScreenState();
}

class _CinevaStoryScreenState extends ConsumerState<CinevaStoryScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const Duration _slideDuration = Duration(milliseconds: 5800);

  late StoryPeriod _activePeriod;
  late AnimationController _progressController;
  final FocusNode _keyboardFocusNode = FocusNode();
  final GlobalKey _captureBoundaryKey = GlobalKey();
  final StoryAudioController _audioController = StoryAudioController();

  int _currentIndex = 0;
  bool _isPaused = false;
  bool _isMuted = false;
  bool _isSharing = false;
  double _verticalDragOffset = 0.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _activePeriod = widget.initialPeriod;

    _progressController = AnimationController(
      vsync: this,
      duration: _slideDuration,
    )..addStatusListener(_onProgressStatusChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _keyboardFocusNode.requestFocus();
      final data = _resolveData();
      if (data.hasEnoughData && data.activeSlides.isNotEmpty) {
        _progressController.forward(from: 0.0);
        if (widget.enableAudio) {
          _audioController.initAndPlay();
        }
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _progressController.stop();
      _audioController.setPaused(true);
    } else if (state == AppLifecycleState.resumed && !_isPaused) {
      final data = _resolveData();
      if (data.hasEnoughData &&
          _currentIndex < data.activeSlides.length &&
          _progressController.value < 1.0) {
        _progressController.forward();
      }
      _audioController.setPaused(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _progressController.removeStatusListener(_onProgressStatusChanged);
    _progressController.dispose();
    _keyboardFocusNode.dispose();
    _audioController.dispose();
    super.dispose();
  }

  CinevaStoryData _resolveData() {
    if (widget.storyDataOverride != null) return widget.storyDataOverride!;
    return ref.read(cinevaStoryProvider(_activePeriod));
  }

  void _onProgressStatusChanged(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted) return;
    final data = _resolveData();
    if (_currentIndex < data.activeSlides.length - 1) {
      _goToSlide(_currentIndex + 1, data.activeSlides.length);
    }
  }

  void _goToSlide(int targetIndex, int slideCount) {
    if (slideCount <= 0) return;
    final clamped = targetIndex.clamp(0, slideCount - 1);
    HapticFeedback.selectionClick();
    setState(() {
      _currentIndex = clamped;
      _isPaused = false;
    });
    _audioController.setPaused(false);
    _progressController.forward(from: 0.0);
  }

  void _nextSlide(int slideCount) {
    if (_currentIndex < slideCount - 1) {
      _goToSlide(_currentIndex + 1, slideCount);
    } else {
      // On final slide, complete progress bar cleanly
      _progressController.value = 1.0;
    }
  }

  void _prevSlide(int slideCount) {
    if (_currentIndex > 0) {
      _goToSlide(_currentIndex - 1, slideCount);
    } else {
      _goToSlide(0, slideCount);
    }
  }

  void _setPaused(bool paused) {
    if (_isPaused == paused) return;
    setState(() => _isPaused = paused);
    if (paused) {
      _progressController.stop();
      _audioController.setPaused(true);
    } else {
      if (_progressController.value < 1.0) {
        _progressController.forward();
      }
      _audioController.setPaused(false);
    }
  }

  void _togglePause() => _setPaused(!_isPaused);

  Future<void> _toggleMute() async {
    await _audioController.toggleMute();
    if (!mounted) return;
    setState(() => _isMuted = _audioController.isMuted);
  }

  void _replay(int slideCount) {
    _goToSlide(0, slideCount);
  }

  void _closeScreen() {
    if (!mounted) return;
    Navigator.of(context).maybePop();
  }

  void _switchPeriod(StoryPeriod newPeriod) {
    setState(() {
      _activePeriod = newPeriod;
      _currentIndex = 0;
      _isPaused = false;
    });
    final data = _resolveData();
    if (data.hasEnoughData && data.activeSlides.isNotEmpty) {
      _progressController.forward(from: 0.0);
      if (widget.enableAudio) {
        _audioController.initAndPlay();
      }
    } else {
      _progressController.stop();
    }
  }

  Future<void> _handleShareCurrentSlide({
    required StorySlideType slideType,
    required AppStrings s,
  }) async {
    if (_isSharing) return;
    final wasPaused = _isPaused;
    _setPaused(true);
    setState(() => _isSharing = true);

    try {
      // Let RepaintBoundary settle cleanly before capture
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final ok = await StoryShareService.shareSlide(
        boundaryKey: _captureBoundaryKey,
        captionText: s.storyShareCaption,
        fileTag: '${_activePeriod.wireKey}_${slideType.name}',
      );
      if (!mounted) return;
      if (ok) {
        final isAndroid = !kIsWeb && Platform.isAndroid;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.darkSurfaceElevated,
            behavior: SnackBarBehavior.floating,
            content: Text(
              isAndroid ? s.storyShareSuccess : s.storyShareSaved,
              style: GoogleFonts.plusJakartaSans(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSharing = false);
        if (!wasPaused) _setPaused(false);
      }
    }
  }

  KeyEventResult _handleKeyEvent(
    FocusNode node,
    KeyEvent event,
    int slideCount,
  ) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape) {
      _closeScreen();
      return KeyEventResult.handled;
    }
    if (slideCount <= 0) return KeyEventResult.ignored;

    if (key == LogicalKeyboardKey.arrowRight) {
      _nextSlide(slideCount);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _prevSlide(slideCount);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space) {
      _togglePause();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyM) {
      _toggleMute();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final lang = ref.watch(appLanguageProvider);
    final CinevaStoryData data = widget.storyDataOverride ??
        ref.watch(cinevaStoryProvider(_activePeriod));

    final slides = data.activeSlides;
    final hasSlides = data.hasEnoughData && slides.isNotEmpty;
    final safeIndex = hasSlides ? _currentIndex.clamp(0, slides.length - 1) : 0;
    final currentSlide = hasSlides ? slides[safeIndex] : StorySlideType.intro;
    final isLastSlide = hasSlides && safeIndex == slides.length - 1;

    final screenSize = MediaQuery.sizeOf(context);
    final isWidescreen = screenSize.width >= 720;

    return Focus(
      focusNode: _keyboardFocusNode,
      autofocus: true,
      onKeyEvent: (node, event) =>
          _handleKeyEvent(node, event, hasSlides ? slides.length : 0),
      child: Scaffold(
        backgroundColor: AppColors.darkBackground,
        body: !hasSlides
            ? Stack(
                children: [
                  StoryEmptyPreviewView(
                    period: _activePeriod,
                    s: s,
                    onClose: _closeScreen,
                    onSwitchPeriod: widget.storyDataOverride == null
                        ? _switchPeriod
                        : null,
                  ),
                  Positioned(
                    top: MediaQuery.paddingOf(context).top + 12,
                    right: 16,
                    child: _CircleChromeButton(
                      icon: Icons.close_rounded,
                      tooltip: s.tr('Tutup', 'Close', 'बंद करें'),
                      onTap: _closeScreen,
                    ),
                  ),
                ],
              )
            : isWidescreen
                ? _buildDesktopWidescreenLayout(
                    data: data,
                    slides: slides,
                    currentIndex: safeIndex,
                    currentSlide: currentSlide,
                    isLastSlide: isLastSlide,
                    s: s,
                    lang: lang,
                  )
                : _buildMobileFullScreenLayout(
                    data: data,
                    slides: slides,
                    currentIndex: safeIndex,
                    currentSlide: currentSlide,
                    isLastSlide: isLastSlide,
                    s: s,
                    lang: lang,
                  ),
      ),
    );
  }

  /// Mobile full-screen vertical Story layout with tap, hold-to-pause & swipe-down-to-close.
  Widget _buildMobileFullScreenLayout({
    required CinevaStoryData data,
    required List<StorySlideType> slides,
    required int currentIndex,
    required StorySlideType currentSlide,
    required bool isLastSlide,
    required AppStrings s,
    required AppLanguage lang,
  }) {
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: (details) {
        if (details.delta.dy > 0) {
          setState(() {
            _verticalDragOffset =
                (_verticalDragOffset + details.delta.dy).clamp(0.0, 220.0);
          });
        }
      },
      onVerticalDragEnd: (_) {
        if (_verticalDragOffset > 105) {
          _closeScreen();
        } else {
          setState(() => _verticalDragOffset = 0.0);
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        transform: Matrix4.translationValues(0, _verticalDragOffset * 0.45, 0),
        child: _buildStoryCanvasStack(
          data: data,
          slides: slides,
          currentIndex: currentIndex,
          currentSlide: currentSlide,
          isLastSlide: isLastSlide,
          s: s,
          lang: lang,
          topInset: topPad + 10,
          bottomInset: bottomPad + 14,
          isDesktop: false,
        ),
      ),
    );
  }

  /// Windows / Widescreen centered 9:16 vertical Story frame surrounded by blurred ambient art
  /// with external left/right navigation arrows & keyboard hint.
  Widget _buildDesktopWidescreenLayout({
    required CinevaStoryData data,
    required List<StorySlideType> slides,
    required int currentIndex,
    required StorySlideType currentSlide,
    required bool isLastSlide,
    required AppStrings s,
    required AppLanguage lang,
  }) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Ambient surround backdrop
        StoryAmbientBackground(
          slideType: currentSlide,
          backdropPath: data.heroBackdropPath,
          showBackdropBlur: true,
        ),
        // Dark dim layer so the centered 9:16 canvas pops cleanly
        ColoredBox(color: Colors.black.withValues(alpha: 0.48)),

        // Centered 9:16 Story canvas + external navigation arrows
        SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 16),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Left arrow button
                    _DesktopNavArrowButton(
                      icon: Icons.chevron_left_rounded,
                      enabled: currentIndex > 0,
                      onTap: () => _prevSlide(slides.length),
                    ),
                    const SizedBox(width: 24),
                    // Centered 9:16 canvas
                    AspectRatio(
                      aspectRatio: 9 / 16,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(26),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.6),
                              blurRadius: 48,
                              offset: const Offset(0, 18),
                            ),
                          ],
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.12),
                            width: 1,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(25),
                          child: _buildStoryCanvasStack(
                            data: data,
                            slides: slides,
                            currentIndex: currentIndex,
                            currentSlide: currentSlide,
                            isLastSlide: isLastSlide,
                            s: s,
                            lang: lang,
                            topInset: 14,
                            bottomInset: 16,
                            isDesktop: true,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 24),
                    // Right arrow button
                    _DesktopNavArrowButton(
                      icon: Icons.chevron_right_rounded,
                      enabled: currentIndex < slides.length - 1,
                      onTap: () => _nextSlide(slides.length),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                s.storyDesktopHint,
                style: GoogleFonts.plusJakartaSans(
                  color: Colors.white.withValues(alpha: 0.55),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 14),
            ],
          ),
        ),
      ],
    );
  }

  /// Core 9:16 Story stack separating the clean [RepaintBoundary] capture area
  /// from interactive top/bottom overlay chrome.
  Widget _buildStoryCanvasStack({
    required CinevaStoryData data,
    required List<StorySlideType> slides,
    required int currentIndex,
    required StorySlideType currentSlide,
    required bool isLastSlide,
    required AppStrings s,
    required AppLanguage lang,
    required double topInset,
    required double bottomInset,
    required bool isDesktop,
  }) {
    final showBackdropBlur = currentSlide == StorySlideType.topTitles ||
        currentSlide == StorySlideType.summaryCard;

    return Stack(
      fit: StackFit.expand,
      children: [
        // ── 1. CLEAN CAPTURE CANVAS (No progress bars or action buttons!) ──
        RepaintBoundary(
          key: _captureBoundaryKey,
          child: Stack(
            fit: StackFit.expand,
            children: [
              StoryAmbientBackground(
                slideType: currentSlide,
                backdropPath: data.heroBackdropPath,
                showBackdropBlur: showBackdropBlur,
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 340),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: KeyedSubtree(
                  key: ValueKey('${_activePeriod.wireKey}_${currentSlide.name}'),
                  child: buildStorySlideContent(
                    slideType: currentSlide,
                    data: data,
                    s: s,
                    lang: lang,
                  ),
                ),
              ),
              // Subtle Cineva signature watermark inside captured 9:16 frame
              Positioned(
                left: 24,
                right: 24,
                bottom: bottomInset + 54,
                child: IgnorePointer(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'CINEVA',
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white.withValues(alpha: 0.34),
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 2.2,
                        ),
                      ),
                      Text(
                        storyPeriodLabel(data.period, s),
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white.withValues(alpha: 0.3),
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

        // ── 2. TAP & LONG-PRESS GESTURE LAYER ──
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTapUp: (details) {
                  final tapX = details.localPosition.dx;
                  if (tapX < constraints.maxWidth * 0.30) {
                    _prevSlide(slides.length);
                  } else {
                    _nextSlide(slides.length);
                  }
                },
                onLongPressStart: (_) => _setPaused(true),
                onLongPressEnd: (_) => _setPaused(false),
              );
            },
          ),
        ),

        // ── 3. TOP CHROME: Segmented Progress Bar + Audio & Close Controls ──
        Positioned(
          top: topInset,
          left: 14,
          right: 14,
          child: Column(
            children: [
              // Segmented progress bars
              AnimatedBuilder(
                animation: _progressController,
                builder: (context, _) {
                  return Row(
                    children: List.generate(slides.length, (i) {
                      double fill = 0.0;
                      if (i < currentIndex) {
                        fill = 1.0;
                      } else if (i == currentIndex) {
                        fill = _progressController.value;
                      }
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2.5),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(100),
                            child: LinearProgressIndicator(
                              value: fill,
                              minHeight: 3.0,
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.22),
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                Colors.white,
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  );
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  // Brand pill + pause indicator
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.38),
                      borderRadius: BorderRadius.circular(100),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Text(
                          s.storyTitle,
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (_isPaused) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.pause_rounded,
                            size: 13,
                            color: Colors.white.withValues(alpha: 0.75),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Spacer(),
                  _CircleChromeButton(
                    icon: _isMuted
                        ? Iconsax.volume_slash
                        : Iconsax.volume_high,
                    tooltip: _isMuted
                        ? s.tr('Nyalakan Suara', 'Unmute', 'अनम्यूट')
                        : s.tr('Bisukan', 'Mute', 'म्यूट'),
                    onTap: _toggleMute,
                  ),
                  const SizedBox(width: 8),
                  _CircleChromeButton(
                    icon: Icons.close_rounded,
                    tooltip: s.tr('Tutup', 'Close', 'बंद करें'),
                    onTap: _closeScreen,
                  ),
                ],
              ),
            ],
          ),
        ),

        // ── 4. BOTTOM CHROME: Share Button (Every Slide) + Replay on Last Slide ──
        Positioned(
          left: 18,
          right: 18,
          bottom: bottomInset,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _isSharing
                          ? null
                          : () => _handleShareCurrentSlide(
                                slideType: currentSlide,
                                s: s,
                              ),
                      icon: _isSharing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Iconsax.share, size: 17),
                      label: Text(
                        s.storyShareSlide,
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isLastSlide
                            ? AppColors.primary
                            : Colors.white.withValues(alpha: 0.14),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                  if (isLastSlide) ...[
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: () => _replay(slides.length),
                      icon: const Icon(Iconsax.refresh, size: 16),
                      label: Text(
                        s.storyReplay,
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.24),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (!isDesktop) ...[
                const SizedBox(height: 8),
                Text(
                  s.storyTapHint,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    color: Colors.white.withValues(alpha: 0.42),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _CircleChromeButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _CircleChromeButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.42),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(icon, color: Colors.white, size: 19),
          ),
        ),
      ),
    );
  }
}

class _DesktopNavArrowButton extends StatelessWidget {
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  const _DesktopNavArrowButton({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1.0 : 0.25,
      child: Material(
        color: Colors.white.withValues(alpha: 0.1),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: enabled ? onTap : null,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(icon, color: Colors.white, size: 28),
          ),
        ),
      ),
    );
  }
}
