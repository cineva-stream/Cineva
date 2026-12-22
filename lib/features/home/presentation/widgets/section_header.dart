import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/cineva_tokens.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../../shared/widgets/tv_focusable.dart';

/// Quiet, typographic section header aligned to the 4px grid.
///
/// Hierarchy comes from type size, color, and spacing—without glowing accent bars
/// or decorative section icons competing with the movie artwork below.
class SectionHeader extends ConsumerWidget {
  final String title;
  final IconData? icon;
  final VoidCallback? onSeeAll;
  final String? seeAllLabel;

  const SectionHeader({
    super.key,
    required this.title,
    this.icon,
    this.onSeeAll,
    this.seeAllLabel,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: CinevaTokens.s16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
                letterSpacing: -0.2,
              ),
            ),
          ),
          const SizedBox(width: CinevaTokens.s8),
          if (onSeeAll != null)
            TvFocusable(
              focusedScale: 1.02,
              borderRadius: BorderRadius.circular(CinevaTokens.radiusTag),
              onTap: onSeeAll,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: CinevaTokens.s8,
                  vertical: CinevaTokens.s4,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      seeAllLabel ?? ref.watch(appStringsProvider).homeSeeAll,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textSecondary,
                        letterSpacing: 0,
                      ),
                    ),
                    const SizedBox(width: CinevaTokens.s4),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: AppColors.textMuted,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
