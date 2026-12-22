import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/localization/app_strings.dart';
import '../../data/services/next_episode_timing_service.dart';
import '../../domain/models/next_episode_timing.dart';

/// Right side panel inside [PlayerScreen] letting viewers contribute when the
/// Next Episode card should appear for a TV series not yet in Supabase.
class NextEpisodeTimingPanel extends StatefulWidget {
  final int tmdbId;
  final int season;
  final int? episode;
  final String seriesTitle;
  final Duration currentPosition;
  final Duration totalDuration;
  final AppStrings s;
  final ValueChanged<NextEpisodeTiming> onSubmitted;
  final VoidCallback onSkip;

  const NextEpisodeTimingPanel({
    super.key,
    required this.tmdbId,
    required this.season,
    this.episode,
    required this.seriesTitle,
    required this.currentPosition,
    required this.totalDuration,
    required this.s,
    required this.onSubmitted,
    required this.onSkip,
  });

  @override
  State<NextEpisodeTimingPanel> createState() => _NextEpisodeTimingPanelState();
}

class _NextEpisodeTimingPanelState extends State<NextEpisodeTimingPanel> {
  static const List<int> _presets = [30, 45, 60, 90, 120];

  final TextEditingController _minController = TextEditingController(text: '0');
  final TextEditingController _secController = TextEditingController(text: '45');
  int _selectedSeconds = NextEpisodeTimingService.defaultLeadSeconds;
  bool _applyEntireSeries = true;
  bool _submitting = false;
  String? _errorText;

  @override
  void dispose() {
    _minController.dispose();
    _secController.dispose();
    super.dispose();
  }

  void _selectSeconds(int seconds) {
    final clamped = seconds.clamp(
      NextEpisodeTimingService.minLeadSeconds,
      NextEpisodeTimingService.maxLeadSeconds,
    );
    setState(() {
      _selectedSeconds = clamped;
      _minController.text = '${clamped ~/ 60}';
      _secController.text = (clamped % 60).toString().padLeft(2, '0');
      _errorText = null;
    });
  }

  void _syncFromTextFields() {
    final mins = int.tryParse(_minController.text.trim()) ?? 0;
    final secs = int.tryParse(_secController.text.trim()) ?? 0;
    final total = (mins * 60) + secs;
    setState(() {
      _selectedSeconds = total;
      if (total < NextEpisodeTimingService.minLeadSeconds ||
          total > NextEpisodeTimingService.maxLeadSeconds) {
        _errorText = widget.s.nextEpTimingOutOfRange;
      } else {
        _errorText = null;
      }
    });
  }

  Future<void> _handleSubmit() async {
    if (_submitting) return;
    if (_selectedSeconds < NextEpisodeTimingService.minLeadSeconds ||
        _selectedSeconds > NextEpisodeTimingService.maxLeadSeconds) {
      setState(() => _errorText = widget.s.nextEpTimingOutOfRange);
      return;
    }
    setState(() {
      _submitting = true;
      _errorText = null;
    });
    final saved = await NextEpisodeTimingService.submitTiming(
      tmdbId: widget.tmdbId,
      season: widget.season,
      episode: widget.episode,
      seriesTitle: widget.seriesTitle,
      secondsBeforeEnd: _selectedSeconds,
      applyToEntireSeries: _applyEntireSeries,
      episodeDurationSeconds: widget.totalDuration.inSeconds > 0
          ? widget.totalDuration.inSeconds
          : null,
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
    final markNowSecs = NextEpisodeTimingService.computeSecondsBeforeEnd(
      position: widget.currentPosition,
      duration: widget.totalDuration,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
      children: [
        Text(
          widget.seriesTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.primary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          s.nextEpTimingSubtitle,
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textSecondary,
            fontSize: 12,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 14),

        if (markNowSecs != null) ...[
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              key: const Key('next_ep_mark_now_btn'),
              onPressed: () => _selectSeconds(markNowSecs),
              icon: const Icon(Icons.flag_rounded, size: 16),
              label: Text(
                '${s.nextEpTimingMarkNow} (${NextEpisodeTimingService.formatLeadDuration(markNowSecs)})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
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
          const SizedBox(height: 14),
        ],

        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _presets.map((sec) {
            final selected = _selectedSeconds == sec;
            return ChoiceChip(
              label: Text(
                NextEpisodeTimingService.formatLeadDuration(sec),
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.black : AppColors.textSecondary,
                ),
              ),
              selected: selected,
              selectedColor: AppColors.primary,
              backgroundColor: AppColors.surface,
              side: BorderSide(
                color: selected
                    ? AppColors.primary
                    : AppColors.subtleFillStrong,
              ),
              showCheckmark: false,
              onSelected: (_) => _selectSeconds(sec),
            );
          }).toList(),
        ),
        SizedBox(height: 14),

        Text(
          s.nextEpTimingManualLabel,
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textSecondary,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('next_ep_min_input'),
                controller: _minController,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(1),
                ],
                onChanged: (_) => _syncFromTextFields(),
                style: GoogleFonts.jetBrainsMono(
                  color: AppColors.textPrimary,
                  fontSize: 14,
                ),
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
              child: Text(
                ':',
                style: TextStyle(color: AppColors.textMuted, fontSize: 16),
              ),
            ),
            Expanded(
              child: TextField(
                key: const Key('next_ep_sec_input'),
                controller: _secController,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(2),
                ],
                onChanged: (_) => _syncFromTextFields(),
                style: GoogleFonts.jetBrainsMono(
                  color: AppColors.textPrimary,
                  fontSize: 14,
                ),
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
        ),

        if (_errorText != null) ...[
          const SizedBox(height: 8),
          Text(
            _errorText!,
            style: TextStyle(color: AppColors.error, fontSize: 11.5),
          ),
        ],

        const SizedBox(height: 12),
        InkWell(
          onTap: () => setState(() => _applyEntireSeries = !_applyEntireSeries),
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

        SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            key: const Key('next_ep_submit_btn'),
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
            key: const Key('next_ep_skip_btn'),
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
}
