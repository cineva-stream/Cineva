import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../shared/widgets/tv_focusable.dart';
import '../../data/services/skip_intro_timing_service.dart';

/// Minimalist Cineva black floating pill for skipping Movie & TV intros.
/// Displays `+1m` when using the default fallback or exact `MM:SS` target
/// when community timestamps are loaded from Supabase.
class SkipIntroFloatingPill extends StatelessWidget {
  final SkipIntroEvaluation evaluation;
  final AppStrings s;
  final VoidCallback onSkip;
  final VoidCallback onDismiss;
  final VoidCallback? onSetTiming;

  const SkipIntroFloatingPill({
    super.key,
    required this.evaluation,
    required this.s,
    required this.onSkip,
    required this.onDismiss,
    this.onSetTiming,
  });

  @override
  Widget build(BuildContext context) {
    final targetLabel = SkipIntroTimingService.formatTimestamp(
      evaluation.targetPosition.inSeconds,
    );
    final label = evaluation.isCommunity
        ? '${s.skipIntroLabel} · $targetLabel'
        : s.skipIntroDefaultLabel;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: AppColors.textPrimary.withValues(alpha: 0.09),
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.75),
            blurRadius: 20,
            spreadRadius: 1,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TvFocusable(
            key: const Key('skip_intro_action_btn'),
            onTap: onSkip,
            borderRadius: BorderRadius.circular(13),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.fast_forward_rounded,
                    color: AppColors.primary,
                    size: 17,
                  ),
                  SizedBox(width: 7),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: GoogleFonts.plusJakartaSans(
                          color: AppColors.textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (onSetTiming != null)
                        GestureDetector(
                          key: const Key('skip_intro_set_link'),
                          onTap: onSetTiming,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: Text(
                              s.skipIntroSetChip,
                              style: GoogleFonts.plusJakartaSans(
                                color: AppColors.primary,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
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
          Container(
            width: 0.8,
            height: 22,
            color: AppColors.subtleFillStrong,
          ),
          TvFocusable(
            key: const Key('skip_intro_dismiss_btn'),
            onTap: onDismiss,
            borderRadius: BorderRadius.circular(13),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
              child: Icon(
                Icons.close_rounded,
                color: AppColors.textSecondary,
                size: 16,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
