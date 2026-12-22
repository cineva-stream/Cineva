import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../backup/presentation/providers/backup_providers.dart';
import '../../../profile/presentation/providers/profile_provider.dart';
import '../../data/services/rating_prompt_service.dart';
import '../../domain/models/rating_prompt_config.dart';

/// Interactive 5-star rating bar supporting exact 0.5 increments (`0.5` to `5.0`)
/// via tapping the left/right half of any star OR dragging smoothly across stars.
class HalfStarRatingBar extends StatelessWidget {
  final double rating;
  final ValueChanged<double> onChanged;
  final double starSize;

  const HalfStarRatingBar({
    super.key,
    required this.rating,
    required this.onChanged,
    this.starSize = 42,
  });

  double _computeRatingFromLocalDx(double localDx, double totalWidth) {
    if (totalWidth <= 0) return 0.5;
    final ratio = (localDx / totalWidth).clamp(0.0, 1.0);
    // Map [0..1] to 10 half-star steps (0.5 .. 5.0)
    final steps = (ratio * 10).ceil().clamp(1, 10);
    return steps * 0.5;
  }

  void _emitIfChanged(double next) {
    final normalized = RatingPromptService.normalizeHalfStarRating(next);
    if (normalized != rating) {
      HapticFeedback.selectionClick();
      onChanged(normalized);
    }
  }

  @override
  Widget build(BuildContext context) {
    const starCount = 5;
    const gap = 8.0;
    final totalWidth = starCount * starSize + (starCount - 1) * gap;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (details) {
        _emitIfChanged(
          _computeRatingFromLocalDx(details.localPosition.dx, totalWidth),
        );
      },
      onHorizontalDragUpdate: (details) {
        _emitIfChanged(
          _computeRatingFromLocalDx(details.localPosition.dx, totalWidth),
        );
      },
      child: SizedBox(
        width: totalWidth,
        height: starSize + 8,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(starCount, (index) {
            final starNumber = index + 1;
            IconData icon;
            Color color;

            if (rating >= starNumber) {
              icon = Icons.star_rounded;
              color = AppColors.primary;
            } else if (rating >= starNumber - 0.5) {
              icon = Icons.star_half_rounded;
              color = AppColors.primary;
            } else {
              icon = Icons.star_outline_rounded;
              color = Theme.of(context).brightness == Brightness.light
                  ? const Color(0x40141416)
                  : AppColors.borderFocused;
            }

            return Padding(
              padding: EdgeInsets.only(right: index < starCount - 1 ? gap : 0),
              child: AnimatedScale(
                scale: rating >= starNumber - 0.5 ? 1.05 : 1.0,
                duration: const Duration(milliseconds: 140),
                child: Icon(icon, size: starSize, color: color),
              ),
            );
          }),
        ),
      ),
    );
  }
}

/// Borderless minimalist Cineva dark modal for "Rating App & Suggestion".
class AppRatingModal extends ConsumerStatefulWidget {
  final RatingPromptConfig config;

  /// When true, renders compactly inside [PlayerScreen]'s collapsible right
  /// side panel so the video smoothly shrinks instead of being obscured.
  final bool isSidePanel;

  /// Optional close callback (used by side panel mode to slide panel closed).
  final VoidCallback? onClose;

  /// Optional test hook overriding submission.
  final Future<bool> Function({
    required String promptId,
    required double rating,
    required String suggestion,
  })? onSubmitOverride;

  /// Optional test hook overriding snooze persistence.
  final Future<void> Function(String promptId)? onSnoozeOverride;

  /// Optional test hook overriding permanent dismissal persistence.
  final Future<void> Function(String promptId)? onDismissForeverOverride;

  const AppRatingModal({
    super.key,
    required this.config,
    this.isSidePanel = false,
    this.onClose,
    this.onSubmitOverride,
    this.onSnoozeOverride,
    this.onDismissForeverOverride,
  });

  static Future<void> show(
    BuildContext context, {
    required RatingPromptConfig config,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      barrierColor: Colors.black.withValues(
        alpha: AppColors.isLight ? 0.38 : 0.72,
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => AppRatingModal(config: config),
    );
  }

  @override
  ConsumerState<AppRatingModal> createState() => _AppRatingModalState();
}

class _AppRatingModalState extends ConsumerState<AppRatingModal> {
  final TextEditingController _suggestionController = TextEditingController();
  double _selectedRating = 0.0;
  bool _isSubmitting = false;
  String? _errorText;

  @override
  void dispose() {
    _suggestionController.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    if (_selectedRating < 0.5 || _isSubmitting) return;
    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });

    final s = ref.read(appStringsProvider);
    final profile = ref.read(userProfileProvider);
    final googleSync = ref.read(googleSyncProvider);

    bool ok;
    if (widget.onSubmitOverride != null) {
      ok = await widget.onSubmitOverride!(
        promptId: widget.config.promptId,
        rating: _selectedRating,
        suggestion: _suggestionController.text.trim(),
      );
    } else {
      ok = await RatingPromptService.submitRating(
        promptId: widget.config.promptId,
        rating: _selectedRating,
        suggestion: _suggestionController.text.trim(),
        name: profile.name,
        username: profile.username,
        email: googleSync.email,
      );
    }

    if (!mounted) return;
    if (ok) {
      if (widget.onClose != null) {
        setState(() => _isSubmitting = false);
        widget.onClose!();
      } else {
        final popped = await Navigator.of(context).maybePop();
        if (!mounted) return;
        if (!popped) {
          setState(() => _isSubmitting = false);
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surfaceElevated,
          behavior: SnackBarBehavior.floating,
          content: Text(
            s.ratingSubmitSuccess,
            style: GoogleFonts.plusJakartaSans(
              color: AppColors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      );
    } else {
      setState(() {
        _isSubmitting = false;
        _errorText = s.ratingSubmitError;
      });
    }
  }

  Future<void> _handleSnooze() async {
    if (widget.onSnoozeOverride != null) {
      await widget.onSnoozeOverride!(widget.config.promptId);
    } else {
      await RatingPromptService.snoozePrompt(widget.config.promptId);
    }
    if (!mounted) return;
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      await Navigator.of(context).maybePop();
    }
  }

  Future<void> _handleDismissForever() async {
    if (widget.onDismissForeverOverride != null) {
      await widget.onDismissForeverOverride!(widget.config.promptId);
    } else {
      await RatingPromptService.markPromptDone(widget.config.promptId);
    }
    if (!mounted) return;
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      await Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final lang = ref.watch(appLanguageProvider);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final compact = widget.isSidePanel;
    final primaryText = compact ? AppColors.textPrimary : AppColors.textPrimary;
    final secondaryText =
        compact ? AppColors.textSecondary : AppColors.textSecondary;
    final mutedText = compact ? AppColors.textMuted : AppColors.textMuted;
    final fieldFill = compact ? AppColors.surface : AppColors.surfaceElevated;
    final subtleBorder =
        compact ? AppColors.borderFocused : AppColors.borderFocused;

    return SafeArea(
      top: !compact,
      left: !compact,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          compact ? 16 : 24,
          compact ? 8 : 14,
          compact ? 16 : 24,
          (compact ? 16 : 20) + bottomInset,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!compact) ...[
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: subtleBorder,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                const SizedBox(height: 20),
              ],
              Text(
                widget.config.localizedTitle(lang),
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  color: primaryText,
                  fontSize: compact ? 16.5 : 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                widget.config.localizedDescription(lang),
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  color: secondaryText,
                  fontSize: compact ? 12.5 : 13.5,
                  height: 1.45,
                ),
              ),
              SizedBox(height: compact ? 16 : 22),

              // Interactive 0.5-increment star picker
              FittedBox(
                fit: BoxFit.scaleDown,
                child: HalfStarRatingBar(
                  rating: _selectedRating,
                  starSize: compact ? 34 : 42,
                  onChanged: (val) => setState(() => _selectedRating = val),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _selectedRating >= 0.5
                    ? '${_selectedRating.toStringAsFixed(1)} / 5.0'
                    : s.ratingTapStarHint,
                style: GoogleFonts.jetBrainsMono(
                  color: _selectedRating >= 0.5
                      ? AppColors.primary
                      : mutedText,
                  fontSize: _selectedRating >= 0.5
                      ? (compact ? 14 : 16)
                      : (compact ? 11 : 12),
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: compact ? 14 : 20),

              // Optional suggestion field
              TextField(
                controller: _suggestionController,
                maxLines: compact ? 2 : 3,
                maxLength: 600,
                style: GoogleFonts.plusJakartaSans(
                  color: primaryText,
                  fontSize: compact ? 12.5 : 13.5,
                ),
                decoration: InputDecoration(
                  hintText: s.ratingSuggestionHint,
                  hintStyle: GoogleFonts.plusJakartaSans(
                    color: mutedText,
                    fontSize: compact ? 12 : 13,
                  ),
                  counterStyle: GoogleFonts.jetBrainsMono(
                    color: mutedText,
                    fontSize: 10,
                  ),
                  filled: true,
                  fillColor: fieldFill,
                  contentPadding: EdgeInsets.all(compact ? 12 : 14),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),

              if (_errorText != null) ...[
                const SizedBox(height: 6),
                Text(
                  _errorText!,
                  style: GoogleFonts.plusJakartaSans(
                    color: Colors.redAccent,
                    fontSize: 12,
                  ),
                ),
              ],
              SizedBox(height: compact ? 10 : 14),

              // Submit CTA
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed:
                      (_selectedRating >= 0.5 && !_isSubmitting) ? _handleSubmit : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    disabledBackgroundColor: compact
                        ? AppColors.hairline
                        : AppColors.subtleFillStrong,
                    foregroundColor: Colors.black,
                    disabledForegroundColor: mutedText,
                    elevation: 0,
                    padding: EdgeInsets.symmetric(vertical: compact ? 12 : 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.black,
                          ),
                        )
                      : Text(
                          s.ratingSubmitButton,
                          style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w700,
                            fontSize: compact ? 13 : 14,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 8),

              // Secondary actions: Remind Later (24h) & Don't Show Again
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  TextButton(
                    onPressed: _isSubmitting ? null : _handleSnooze,
                    child: Text(
                      s.ratingLaterButton,
                      style: GoogleFonts.plusJakartaSans(
                        color: secondaryText,
                        fontSize: compact ? 12 : 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '•',
                    style: TextStyle(color: subtleBorder),
                  ),
                  TextButton(
                    onPressed: _isSubmitting ? null : _handleDismissForever,
                    child: Text(
                      s.ratingNeverButton,
                      style: GoogleFonts.plusJakartaSans(
                        color: mutedText,
                        fontSize: compact ? 11.5 : 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
