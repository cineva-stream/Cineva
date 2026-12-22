import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/app_language.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../player/data/services/smart_stream_service.dart';
import '../../../player/data/services/subtitle_service.dart';
import '../../../settings/data/settings_service.dart';
import '../../../settings/data/subtitle_languages.dart';
import '../providers/download_provider.dart';
import '../../data/services/video_download_service.dart';

/// Compact, content-hugging two-step modal bottom sheet with smooth horizontal slide animation:
/// Step 1: Select Quality with Estimated File Size + [Cancel] & [Next] buttons.
/// Step 2: Select Available Subtitle + Auto-Translate Toggle to Primary Subtitle + [Download] button.
class DownloadOptionsModal extends ConsumerStatefulWidget {
  final int tmdbId;
  final String mediaType; // 'movie' or 'tv'
  final String title;
  final String releaseYear;
  final int? season;
  final int? episode;
  final String? episodeTitle;
  final String? posterPath;
  final String? episodeStillPath;
  final String? backdropPath;
  final String? imdbId;
  final int runtimeMinutes;

  /// Optional test overrides to bypass live stream/subtitle network lookups in widget tests.
  final List<ResolutionOption>? initialResolutionsForTest;
  final List<SubtitleInfo>? initialSubtitlesForTest;

  const DownloadOptionsModal({
    super.key,
    required this.tmdbId,
    required this.mediaType,
    required this.title,
    this.releaseYear = '',
    this.season,
    this.episode,
    this.episodeTitle,
    this.posterPath,
    this.episodeStillPath,
    this.backdropPath,
    this.imdbId,
    this.runtimeMinutes = 100,
    this.initialResolutionsForTest,
    this.initialSubtitlesForTest,
  });

  static Future<void> show(
    BuildContext context, {
    required int tmdbId,
    required String mediaType,
    required String title,
    String releaseYear = '',
    int? season,
    int? episode,
    String? episodeTitle,
    String? posterPath,
    String? episodeStillPath,
    String? backdropPath,
    String? imdbId,
    int runtimeMinutes = 100,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      useSafeArea: false,
      backgroundColor: AppColors.background,
      barrierColor: Colors.black.withValues(alpha: 0.78),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      clipBehavior: Clip.antiAlias,
      builder: (_) => DownloadOptionsModal(
        tmdbId: tmdbId,
        mediaType: mediaType,
        title: title,
        releaseYear: releaseYear,
        season: season,
        episode: episode,
        episodeTitle: episodeTitle,
        posterPath: posterPath,
        episodeStillPath: episodeStillPath,
        backdropPath: backdropPath,
        imdbId: imdbId,
        runtimeMinutes: runtimeMinutes,
      ),
    );
  }

  @override
  ConsumerState<DownloadOptionsModal> createState() =>
      _DownloadOptionsModalState();
}

class _DownloadOptionsModalState extends ConsumerState<DownloadOptionsModal> {
  final _videoService = VideoDownloadService();
  final _subtitleService = SubtitleService();

  int _currentStep = 0; // 0 = Quality, 1 = Subtitle
  bool _slidingForward = true;

  bool _isLoadingResolutions = true;
  bool _isLoadingSubtitles = true;

  List<ResolutionOption> _resolutions = [];
  String _selectedResolution = '1080p';

  List<SubtitleInfo> _availableSubtitles = [];
  SubtitleInfo? _selectedSubtitle;
  bool _noSubtitleSelected = false;
  late bool _autoTranslate;

  @override
  void initState() {
    super.initState();
    _autoTranslate = SettingsService.getAutoTranslate();
    if (widget.initialResolutionsForTest != null ||
        widget.initialSubtitlesForTest != null) {
      if (widget.initialResolutionsForTest != null) {
        _resolutions = widget.initialResolutionsForTest!;
        _isLoadingResolutions = false;
        if (_resolutions.isNotEmpty) {
          _selectedResolution = _resolutions.first.label;
        }
      }
      if (widget.initialSubtitlesForTest != null) {
        _availableSubtitles = widget.initialSubtitlesForTest!;
        _isLoadingSubtitles = false;
        if (_availableSubtitles.isNotEmpty) {
          _selectedSubtitle = _availableSubtitles.first;
        }
      }
      return;
    }
    _loadData();
  }

  @override
  void dispose() {
    _subtitleService.dispose();
    super.dispose();
  }

  String _getPrimarySubtitleLangCode() {
    final pref = SettingsService.getDefaultSubtitleLang();
    if (pref.isNotEmpty && pref != 'off') {
      return pref.toLowerCase();
    }
    final appLang = ref.read(appLanguageProvider);
    return appLang == AppLanguage.en
        ? 'en'
        : (appLang == AppLanguage.hi ? 'hi' : 'id');
  }

  Future<void> _loadData() async {
    final resolutionsFuture = _loadResolutions();
    final openSubsFuture = _fetchOpenSubtitles();
    await Future.wait([resolutionsFuture, openSubsFuture]);
  }

  Future<void> _loadResolutions() async {
    try {
      final res = await _videoService.resolveResolutionOptions(
        tmdbId: widget.tmdbId,
        imdbId: widget.imdbId,
        season: widget.season,
        episode: widget.episode,
        runtimeMinutes: widget.runtimeMinutes,
      );
      if (!mounted) return;
      setState(() {
        _resolutions = res;
        _isLoadingResolutions = false;
        if (res.isNotEmpty) {
          _selectedResolution = res.first.label;
          if (res.first.streamSubtitles.isNotEmpty) {
            _mergeAndSelectSubtitles(res.first.streamSubtitles);
          }
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingResolutions = false);
      }
    }
  }

  Future<void> _fetchOpenSubtitles() async {
    try {
      String? resolvedImdb = widget.imdbId;
      if ((resolvedImdb == null || resolvedImdb.isEmpty) && widget.tmdbId > 0) {
        try {
          final ids = await SmartStreamService.resolveIds(
            tmdbId: widget.tmdbId,
            imdbId: widget.imdbId,
            isTv: widget.season != null,
          );
          if (ids.imdbId != null && ids.imdbId!.isNotEmpty) {
            resolvedImdb = ids.imdbId;
          }
        } catch (_) {}
      }

      final primaryLang = _getPrimarySubtitleLangCode();
      final queryLangs = <String>{primaryLang, 'id', 'en'}.join(',');

      List<SubtitleInfo> openSubs = [];
      if (resolvedImdb != null && resolvedImdb.isNotEmpty) {
        openSubs = await _subtitleService.searchByImdbId(
          resolvedImdb,
          language: queryLangs,
          seasonNumber: widget.season,
          episodeNumber: widget.episode,
        );
      }
      if (openSubs.isEmpty && widget.title.isNotEmpty) {
        openSubs = await _subtitleService.searchByQuery(
          widget.title,
          language: queryLangs,
          seasonNumber: widget.season,
          episodeNumber: widget.episode,
        );
      }

      if (!mounted) return;
      setState(() {
        _mergeAndSelectSubtitles(openSubs);
        _isLoadingSubtitles = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingSubtitles = false);
      }
    }
  }

  void _mergeAndSelectSubtitles(List<SubtitleInfo> incoming) {
    final combined = <SubtitleInfo>[..._availableSubtitles, ...incoming];
    final seenKeys = <String>{};
    final deduped = <SubtitleInfo>[];
    final langCounts = <String, int>{};

    for (final sub in combined) {
      final lang = sub.language.toLowerCase().trim();
      final isStream = sub.languageName.toLowerCase().contains('stream') ||
          (sub.downloadUrl != null && sub.downloadUrl!.isNotEmpty);
      final key = '${lang}_${isStream ? 'stream' : sub.id}';
      if (!seenKeys.add(key)) continue;

      final countKey = '${lang}_${isStream ? 's' : 'o'}';
      final currentCount = langCounts[countKey] ?? 0;
      if (isStream && currentCount >= 1) continue;
      if (!isStream && currentCount >= 2) continue;
      langCounts[countKey] = currentCount + 1;

      deduped.add(sub);
    }

    final primaryLang = _getPrimarySubtitleLangCode();
    deduped.sort((a, b) {
      int score(SubtitleInfo item) {
        final l = item.language.toLowerCase();
        final isStream = item.languageName.toLowerCase().contains('stream') ||
            (item.downloadUrl != null && item.downloadUrl!.isNotEmpty);
        int s = 0;
        if (l == primaryLang) {
          s += 100;
        } else if (l == 'id') {
          s += 80;
        } else if (l == 'en') {
          s += 60;
        }
        if (isStream) s += 10;
        return s;
      }

      return score(b).compareTo(score(a));
    });

    _availableSubtitles = deduped;

    if (_selectedSubtitle == null &&
        !_noSubtitleSelected &&
        _availableSubtitles.isNotEmpty) {
      _selectedSubtitle = _availableSubtitles.first;
    }
  }

  void _nextPage() {
    setState(() {
      _slidingForward = true;
      _currentStep = 1;
    });
  }

  void _prevPage() {
    setState(() {
      _slidingForward = false;
      _currentStep = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    // Respect Android gesture navigation bar inset accurately in edge-to-edge mode
    final bottomInset = math.max(
      MediaQuery.viewPaddingOf(context).bottom,
      MediaQuery.paddingOf(context).bottom,
    );

    final selectedOption = _resolutions.firstWhere(
      (r) => r.label == _selectedResolution,
      orElse: () => const ResolutionOption(
        label: '1080p',
        title: '1080p Full HD',
        description: '',
        estimatedSizeBytes: 1800000000,
        formattedSize: '1.68 GB',
        isExactSize: true,
        streamUrl: '',
      ),
    );

    return ColoredBox(
      key: const Key('download_options_sheet_root'),
      color: AppColors.background,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Simple Drag Handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.borderFocused,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Content-hugging smooth slide transition between Step 1 and Step 2
          AnimatedSize(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                final isIncoming = child.key == ValueKey<int>(_currentStep);
                final beginOffset = isIncoming
                    ? Offset(_slidingForward ? 1.0 : -1.0, 0.0)
                    : Offset(_slidingForward ? -0.35 : 0.35, 0.0);
                return ClipRect(
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: beginOffset,
                      end: Offset.zero,
                    ).animate(animation),
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                );
              },
              child: _currentStep == 0
                  ? KeyedSubtree(
                      key: const ValueKey<int>(0),
                      child: _buildQualityStep(
                        context,
                        selectedOption,
                        bottomInset,
                        s,
                      ),
                    )
                  : KeyedSubtree(
                      key: const ValueKey<int>(1),
                      child: _buildSubtitleStep(
                        context,
                        selectedOption,
                        bottomInset,
                        s,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  static Divider get _smoothListDivider => Divider(
        height: 1,
        thickness: 0.8,
        indent: 20,
        endIndent: 20,
        color: AppColors.hairline,
      );

  static Divider get _smoothSectionDivider => Divider(
        height: 1,
        thickness: 0.8,
        color: AppColors.hairline,
      );

  /// Step 1: Minimalist flat-list Download Quality selector (no cards, no quality descriptions,
  /// unified Cineva black background, radio chip + exact real file size).
  Widget _buildQualityStep(
    BuildContext context,
    ResolutionOption selectedOption,
    double bottomInset,
    AppStrings s,
  ) {
    final isMovie = widget.mediaType == 'movie';
    final mediaSubtitle = isMovie
        ? (widget.releaseYear.isNotEmpty
            ? '${widget.title} (${widget.releaseYear})'
            : widget.title)
        : '${widget.title} • S${widget.season ?? 1}:E${widget.episode ?? 1}${widget.episodeTitle != null && widget.episodeTitle!.isNotEmpty ? ' - ${widget.episodeTitle}' : ''}';

    final maxListHeight = MediaQuery.sizeOf(context).height * 0.42;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Bottom Sheet Title
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.downloadSheetQualityTitle,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 17.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                mediaSubtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),

        _smoothSectionDivider,

        // Minimalist Quality List (flat rows + smooth hairline dividers + radio button + exact size)
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxListHeight),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: _isLoadingResolutions
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 28,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            s.downloadModalConnecting,
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : _resolutions.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 26,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.cloud_off_rounded,
                              color: AppColors.textMuted,
                              size: 28,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              s.isIndonesian
                                  ? 'Tautan unduhan belum tersedia untuk judul ini'
                                  : 'Download stream not available for this title',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (int i = 0; i < _resolutions.length; i++) ...[
                            _buildMinimalQualityRow(_resolutions[i]),
                            if (i < _resolutions.length - 1) _smoothListDivider,
                          ],
                        ],
                      ),
          ),
        ),

        _smoothSectionDivider,

        // Bottom Buttons: [Batal / Cancel] and [Lanjut / Next] on consistent AppColors.background
        Padding(
          key: const Key('download_quality_footer'),
          padding: EdgeInsets.fromLTRB(20, 12, 20, 14 + bottomInset),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () =>
                      Navigator.of(context, rootNavigator: true).pop(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textPrimary,
                    side: BorderSide(color: AppColors.borderFocused),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    s.downloadSheetCancel,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  key: const Key('download_quality_next_btn'),
                  onPressed: (_isLoadingResolutions ||
                          _resolutions.isEmpty ||
                          selectedOption.streamUrl.isEmpty)
                      ? null
                      : _nextPage,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        s.downloadSheetNext,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.arrow_forward_rounded, size: 17),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMinimalQualityRow(ResolutionOption res) {
    final isSelected = _selectedResolution == res.label;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('download_quality_row_${res.label}'),
        onTap: () => setState(() => _selectedResolution = res.label),
        splashColor: AppColors.primary.withValues(alpha: 0.08),
        highlightColor: AppColors.subtleFill,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
          child: Row(
            children: [
              Icon(
                isSelected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 20,
                color: isSelected ? AppColors.primary : AppColors.textMuted,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  res.label,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 15,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected ? AppColors.primary : AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                res.formattedSize,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected
                      ? AppColors.primary
                      : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Step 2: Minimalist flat-list Select Subtitle sheet (no cards, smooth hairline dividers,
  /// consistent Cineva black background throughout).
  Widget _buildSubtitleStep(
    BuildContext context,
    ResolutionOption selectedOption,
    double bottomInset,
    AppStrings s,
  ) {
    final primaryLangCode = _getPrimarySubtitleLangCode();
    final primaryLangObj = SubtitleLanguageCatalog.findByCode(primaryLangCode);
    final maxListHeight = MediaQuery.sizeOf(context).height * 0.36;

    final subtitleRows = <Widget>[
      for (final sub in _availableSubtitles)
        _buildAvailableSubtitleTile(sub, s),
      if (!_isLoadingSubtitles && _availableSubtitles.isEmpty)
        _buildFallbackPrimarySubtitleTile(primaryLangObj, s),
      _buildNoSubtitleTile(s),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Bottom Sheet Title with Back Arrow
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 20, 12),
          child: Row(
            children: [
              IconButton(
                onPressed: _prevPage,
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.arrow_back_rounded,
                  color: AppColors.textPrimary,
                  size: 21,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.downloadSheetSubtitleTitle,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 17.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${selectedOption.label} • ${selectedOption.formattedSize}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        _smoothSectionDivider,

        // Minimalist Available Subtitles List (no cards, smooth dividers)
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxListHeight),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_isLoadingSubtitles && _availableSubtitles.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          s.downloadSheetLoadingSubtitles,
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),

                for (int i = 0; i < subtitleRows.length; i++) ...[
                  subtitleRows[i],
                  if (i < subtitleRows.length - 1) _smoothListDivider,
                ],
              ],
            ),
          ),
        ),

        _smoothSectionDivider,

        // Flat Auto-Translate Toggle + Download Button Footer on consistent AppColors.background
        Padding(
          key: const Key('download_subtitle_footer'),
          padding: EdgeInsets.fromLTRB(20, 10, 20, 14 + bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Opacity(
                opacity: _noSubtitleSelected ? 0.45 : 1.0,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      Icon(
                        Icons.translate_rounded,
                        color: AppColors.primary,
                        size: 19,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.downloadSheetAutoTranslateTitle(
                                primaryLangObj.name,
                              ),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              s.downloadSheetAutoTranslateDesc(
                                primaryLangObj.name,
                              ),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: !_noSubtitleSelected && _autoTranslate,
                        activeThumbColor: AppColors.primary,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onChanged: _noSubtitleSelected
                            ? null
                            : (val) {
                                setState(() => _autoTranslate = val);
                              },
                      ),
                    ],
                  ),
                ),
              ),

              // Download Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  key: const Key('download_sheet_start_btn'),
                  onPressed: () => _startDownload(selectedOption, s),
                  icon: const Icon(Icons.download_rounded, size: 19),
                  label: Text(
                    '${s.downloadSheetDownloadBtn} (${selectedOption.formattedSize})',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12.5),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAvailableSubtitleTile(SubtitleInfo sub, AppStrings s) {
    final isSelected =
        !_noSubtitleSelected && _selectedSubtitle?.id == sub.id;
    final langObj = SubtitleLanguageCatalog.findByCode(sub.language);
    final isStream = sub.languageName.toLowerCase().contains('stream') ||
        (sub.downloadUrl != null && sub.downloadUrl!.isNotEmpty);
    final sourceLabel = isStream
        ? s.downloadSheetSubSourceStream
        : s.downloadSheetSubSourceOpenSub;
    final detailText = sub.fileName.isNotEmpty && sub.fileName != sub.languageName
        ? '$sourceLabel • ${sub.fileName}'
        : sourceLabel;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('download_subtitle_row_${sub.id}'),
        onTap: () {
          setState(() {
            _noSubtitleSelected = false;
            _selectedSubtitle = sub;
          });
        },
        splashColor: AppColors.primary.withValues(alpha: 0.08),
        highlightColor: AppColors.subtleFill,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          child: Row(
            children: [
              Icon(
                isSelected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 20,
                color: isSelected ? AppColors.primary : AppColors.textMuted,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      langObj.displayName,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w500,
                        color: isSelected
                            ? AppColors.primary
                            : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1.5),
                    Text(
                      detailText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFallbackPrimarySubtitleTile(
    SubtitleLanguage primaryLangObj,
    AppStrings s,
  ) {
    final isSelected = !_noSubtitleSelected;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('download_subtitle_row_fallback'),
        onTap: () {
          setState(() {
            _noSubtitleSelected = false;
          });
        },
        splashColor: AppColors.primary.withValues(alpha: 0.08),
        highlightColor: AppColors.subtleFill,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          child: Row(
            children: [
              Icon(
                isSelected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 20,
                color: isSelected ? AppColors.primary : AppColors.textMuted,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      primaryLangObj.displayName,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w500,
                        color: isSelected
                            ? AppColors.primary
                            : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1.5),
                    Text(
                      s.downloadModalIndonesianPriorityDesc,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNoSubtitleTile(AppStrings s) {
    final isSelected = _noSubtitleSelected;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('download_subtitle_row_none'),
        onTap: () {
          setState(() {
            _noSubtitleSelected = true;
            _selectedSubtitle = null;
          });
        },
        splashColor: AppColors.primary.withValues(alpha: 0.08),
        highlightColor: AppColors.subtleFill,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          child: Row(
            children: [
              Icon(
                isSelected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 20,
                color: isSelected ? AppColors.primary : AppColors.textMuted,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.downloadModalNoSub,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w500,
                        color: isSelected
                            ? AppColors.primary
                            : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1.5),
                    Text(
                      s.downloadModalNoSubDesc,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _startDownload(
    ResolutionOption selectedOption,
    AppStrings s,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final downloadNotifier = ref.read(downloadManagerProvider.notifier);
    final primaryLangCode = _getPrimarySubtitleLangCode();

    final effectiveSubLang = _noSubtitleSelected
        ? 'none'
        : (_autoTranslate
            ? primaryLangCode
            : (_selectedSubtitle?.language ?? primaryLangCode));

    Navigator.of(context, rootNavigator: true).pop();

    await downloadNotifier.startDownload(
          tmdbId: widget.tmdbId,
          mediaType: widget.mediaType,
          title: widget.title,
          releaseYear: widget.releaseYear,
          season: widget.season,
          episode: widget.episode,
          episodeTitle: widget.episodeTitle,
          posterPath: widget.posterPath,
          episodeStillPath: widget.episodeStillPath,
          backdropPath: widget.backdropPath,
          imdbId: widget.imdbId,
          resolution: _selectedResolution,
          streamUrl: selectedOption.streamUrl,
          masterPlaylistUrl: selectedOption.masterPlaylistUrl,
          headers: selectedOption.headers,
          estimatedSizeBytes: selectedOption.estimatedSizeBytes,
          preferredSubtitleLang: effectiveSubLang,
          selectedSubtitle: _noSubtitleSelected ? null : _selectedSubtitle,
          autoTranslate: !_noSubtitleSelected && _autoTranslate,
          targetTranslateLang: primaryLangCode,
          runtimeMinutes: widget.runtimeMinutes,
        );

    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 5),
        backgroundColor: AppColors.surfaceElevated,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        content: Row(
          children: [
            Icon(
              Icons.download_rounded,
              color: AppColors.primary,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                s.downloadModalStartedToast,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        action: SnackBarAction(
          label: s.downloadModalViewToast,
          textColor: AppColors.primary,
          onPressed: () {
            messenger.hideCurrentSnackBar();
            router.push('/downloads');
          },
        ),
      ),
    );
  }
}
