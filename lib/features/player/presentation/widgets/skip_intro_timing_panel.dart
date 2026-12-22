import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/localization/app_strings.dart';
import '../../data/services/skip_intro_timing_service.dart';
import '../../domain/models/skip_intro_timing.dart';

/// Right side panel inside [PlayerScreen] letting viewers mark either:
/// - **End-only** (1 tap at e.g. `03:12` -> jumps directly from start to `03:12`), OR
/// - **Optional Start + End** (for TV series with a cold open before opening credits).
class SkipIntroTimingPanel extends StatefulWidget {
  final String mediaType; // 'movie' or 'tv'
  final int tmdbId;
  final int season;
  final int? episode;
  final String title;
  final Duration currentPosition;
  final Duration totalDuration;
  final AppStrings s;
  final ValueChanged<SkipIntroTiming> onSubmitted;
  final VoidCallback onSkip;

  const SkipIntroTimingPanel({
    super.key,
    required this.mediaType,
    required this.tmdbId,
    this.season = 0,
    this.episode,
    required this.title,
    required this.currentPosition,
    required this.totalDuration,
    required this.s,
    required this.onSubmitted,
    required this.onSkip,
  });

  @override
  State<SkipIntroTimingPanel> createState() => _SkipIntroTimingPanelState();
}

class _SkipIntroTimingPanelState extends State<SkipIntroTimingPanel> {
  final TextEditingController _startMinCtrl = TextEditingController(text: '00');
  final TextEditingController _startSecCtrl = TextEditingController(text: '00');
  final TextEditingController _endMinCtrl = TextEditingController(text: '01');
  final TextEditingController _endSecCtrl = TextEditingController(text: '00');

  int _startSeconds = 0;
  int _endSeconds = SkipIntroTimingService.defaultJumpSeconds;
  bool _applyEntireSeries = true;
  bool _submitting = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final cur = widget.currentPosition.inSeconds;
    if (cur >= SkipIntroTimingService.minEndSeconds &&
        cur <= SkipIntroTimingService.maxEndSeconds) {
      _setEndSeconds(cur);
    }
  }

  @override
  void dispose() {
    _startMinCtrl.dispose();
    _startSecCtrl.dispose();
    _endMinCtrl.dispose();
    _endSecCtrl.dispose();
    super.dispose();
  }

  void _setStartSeconds(int sec) {
    final safe = sec.clamp(0, SkipIntroTimingService.maxEndSeconds - 10);
    setState(() {
      _startSeconds = safe;
      _startMinCtrl.text = (safe ~/ 60).toString().padLeft(2, '0');
      _startSecCtrl.text = (safe % 60).toString().padLeft(2, '0');
      _errorText = null;
    });
  }

  void _setEndSeconds(int sec) {
    final safe = sec.clamp(
      SkipIntroTimingService.minEndSeconds,
      SkipIntroTimingService.maxEndSeconds,
    );
    setState(() {
      _endSeconds = safe;
      _endMinCtrl.text = (safe ~/ 60).toString().padLeft(2, '0');
      _endSecCtrl.text = (safe % 60).toString().padLeft(2, '0');
      if (_startSeconds >= safe) {
        _startSeconds = 0;
        _startMinCtrl.text = '00';
        _startSecCtrl.text = '00';
      }
      _errorText = null;
    });
  }

  void _syncFromInputs() {
    final sMin = int.tryParse(_startMinCtrl.text.trim()) ?? 0;
    final sSec = int.tryParse(_startSecCtrl.text.trim()) ?? 0;
    final eMin = int.tryParse(_endMinCtrl.text.trim()) ?? 0;
    final eSec = int.tryParse(_endSecCtrl.text.trim()) ?? 0;
    final nextStart = (sMin * 60) + sSec;
    final nextEnd = (eMin * 60) + eSec;
    setState(() {
      _startSeconds = nextStart;
      _endSeconds = nextEnd;
      if (nextEnd < SkipIntroTimingService.minEndSeconds ||
          nextEnd > SkipIntroTimingService.maxEndSeconds ||
          nextStart < 0 ||
          nextStart >= nextEnd) {
        _errorText = widget.s.skipIntroOutOfRange;
      } else {
        _errorText = null;
      }
    });
  }

  Future<void> _handleSubmit() async {
    if (_submitting) return;
    if (_endSeconds < SkipIntroTimingService.minEndSeconds ||
        _endSeconds > SkipIntroTimingService.maxEndSeconds ||
        _startSeconds < 0 ||
        _startSeconds >= _endSeconds) {
      setState(() => _errorText = widget.s.skipIntroOutOfRange);
      return;
    }
    setState(() {
      _submitting = true;
      _errorText = null;
    });

    final saved = await SkipIntroTimingService.submitTiming(
      mediaType: widget.mediaType,
      tmdbId: widget.tmdbId,
      season: widget.season,
      episode: widget.episode,
      title: widget.title,
      introStartSeconds: _startSeconds,
      introEndSeconds: _endSeconds,
      applyToEntireSeries: _applyEntireSeries,
    );
    if (!mounted) return;
    setState(() => _submitting = false);
    if (saved != null) {
      widget.onSubmitted(saved);
    } else {
      setState(() {
        _errorText = widget.s.tr(
          'Gagal menyimpan ke server. Coba lagi.',
          'Could not save right now. Please try again.',
          'सहेजा नहीं जा सका। कृपया पुनः प्रयास करें।',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final curSecs = widget.currentPosition.inSeconds;
    final canMarkEndNow = curSecs >= SkipIntroTimingService.minEndSeconds &&
        curSecs <= SkipIntroTimingService.maxEndSeconds;
    final canMarkStartNow =
        curSecs >= 0 && curSecs <= SkipIntroTimingService.maxEndSeconds - 10;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
      children: [
        Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.primary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        SizedBox(height: 6),
        Text(
          s.skipIntroPanelSubtitle,
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textSecondary,
            fontSize: 12,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 14),

        // 1-Tap End-Only Mark (jumps directly from 00:00 -> marked minute:second)
        if (canMarkEndNow) ...[
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              key: const Key('skip_intro_mark_end_btn'),
              onPressed: () {
                _setStartSeconds(0);
                _setEndSeconds(curSecs);
              },
              icon: const Icon(Icons.flag_rounded, size: 16),
              label: Text(
                '${s.skipIntroMarkEndOnly} (${SkipIntroTimingService.formatTimestamp(curSecs)})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary.withValues(alpha: 0.16),
                foregroundColor: AppColors.primary,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(
                    color: AppColors.primary.withValues(alpha: 0.4),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],

        if (canMarkStartNow) ...[
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('skip_intro_mark_start_btn'),
              onPressed: () => _setStartSeconds(curSecs),
              icon: const Icon(Icons.play_arrow_rounded, size: 16),
              label: Text(
                '${s.skipIntroMarkStart} (${SkipIntroTimingService.formatTimestamp(curSecs)})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.textSecondary,
                side: BorderSide(color: AppColors.borderFocused),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
          SizedBox(height: 14),
        ],

        Text(
          s.skipIntroEndField,
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textPrimary,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        _buildMinSecRow(
          minKey: const Key('skip_intro_end_min_input'),
          secKey: const Key('skip_intro_end_sec_input'),
          minCtrl: _endMinCtrl,
          secCtrl: _endSecCtrl,
        ),
        const SizedBox(height: 12),

        Text(
          s.skipIntroStartField,
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textSecondary,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 6),
        _buildMinSecRow(
          minKey: const Key('skip_intro_start_min_input'),
          secKey: const Key('skip_intro_start_sec_input'),
          minCtrl: _startMinCtrl,
          secCtrl: _startSecCtrl,
        ),

        if (_errorText != null) ...[
          const SizedBox(height: 8),
          Text(
            _errorText!,
            style: TextStyle(color: AppColors.error, fontSize: 11.5),
          ),
        ],

        if (widget.mediaType == 'tv' && widget.season > 0) ...[
          const SizedBox(height: 12),
          InkWell(
            onTap: () =>
                setState(() => _applyEntireSeries = !_applyEntireSeries),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Checkbox(
                    value: _applyEntireSeries,
                    activeColor: AppColors.primary,
                    checkColor: Colors.black,
                    visualDensity: VisualDensity.compact,
                    onChanged: (v) =>
                        setState(() => _applyEntireSeries = v ?? true),
                  ),
                  Expanded(
                    child: Text(
                      _applyEntireSeries
                          ? s.nextEpTimingApplySeries
                          : '${s.nextEpTimingApplySeason} (S${widget.season})',
                      style: GoogleFonts.plusJakartaSans(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],

        SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            key: const Key('skip_intro_submit_btn'),
            onPressed: _submitting ? null : _handleSubmit,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.black,
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: _submitting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.black,
                    ),
                  )
                : Text(
                    s.nextEpTimingSubmit,
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: TextButton(
            key: const Key('skip_intro_skip_btn'),
            onPressed: _submitting ? null : widget.onSkip,
            child: Text(
              s.nextEpTimingSkip,
              style: GoogleFonts.plusJakartaSans(
                color: AppColors.textSecondary,
                fontSize: 12.5,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMinSecRow({
    required Key minKey,
    required Key secKey,
    required TextEditingController minCtrl,
    required TextEditingController secCtrl,
  }) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: minKey,
            controller: minCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(2),
            ],
            onChanged: (_) => _syncFromInputs(),
            style: GoogleFonts.jetBrainsMono(color: AppColors.textPrimary, fontSize: 14),
            decoration: InputDecoration(
              suffixText: 'm',
              suffixStyle: TextStyle(color: AppColors.textMuted),
              filled: true,
              fillColor: AppColors.surface,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: AppColors.subtleFillStrong,
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: AppColors.subtleFillStrong,
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 8),
          child: Text(':', style: TextStyle(color: AppColors.textMuted, fontSize: 16)),
        ),
        Expanded(
          child: TextField(
            key: secKey,
            controller: secCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(2),
            ],
            onChanged: (_) => _syncFromInputs(),
            style: GoogleFonts.jetBrainsMono(color: AppColors.textPrimary, fontSize: 14),
            decoration: InputDecoration(
              suffixText: 'd',
              suffixStyle: TextStyle(color: AppColors.textMuted),
              filled: true,
              fillColor: AppColors.surface,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: AppColors.subtleFillStrong,
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: AppColors.subtleFillStrong,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
