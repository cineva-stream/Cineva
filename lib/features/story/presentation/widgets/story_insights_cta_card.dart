import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../domain/models/cineva_story_models.dart';
import '../providers/cineva_story_provider.dart';
import 'story_slides.dart';

/// Permanent Cineva Story entry card inside Watch Statistics (`CinevaInsightsScreen`).
///
/// Lets the user switch periods (This Month, Last Month, This Year, All Time)
/// and launch the interactive animated Story anytime.
class StoryInsightsCtaCard extends ConsumerWidget {
  const StoryInsightsCtaCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appStringsProvider);
    final selectedPeriod = ref.watch(selectedStoryPeriodProvider);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: AppColors.isLight
              ? [
                  AppColors.primary.withValues(alpha: 0.14),
                  AppColors.surfaceVariant,
                  AppColors.surface,
                ]
              : [
                  AppColors.primary.withValues(alpha: 0.2),
                  const Color(0xFF17131E),
                  AppColors.surface,
                ],
        ),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.34),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  Iconsax.video_play,
                  color: AppColors.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.storyCtaTitle,
                      style: GoogleFonts.plusJakartaSans(
                        color: AppColors.textPrimary,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      s.storyCtaSubtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Period selector chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: StoryPeriod.values.map((period) {
                final isSelected = period == selectedPeriod;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(
                      storyPeriodLabel(period, s),
                      style: GoogleFonts.plusJakartaSans(
                        color: isSelected
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                        fontSize: 12,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    selected: isSelected,
                    showCheckmark: false,
                    backgroundColor: AppColors.subtleFill,
                    selectedColor: AppColors.primary.withValues(
                      alpha: AppColors.isLight ? 0.18 : 0.28,
                    ),
                    side: BorderSide(
                      color: isSelected
                          ? AppColors.primary.withValues(alpha: 0.7)
                          : AppColors.hairline,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(100),
                    ),
                    onSelected: (_) {
                      ref.read(selectedStoryPeriodProvider.notifier).state =
                          period;
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                context.push('/story?period=${selectedPeriod.wireKey}');
              },
              icon: const Icon(Iconsax.magic_star, size: 17),
              label: Text(
                '${s.storyPlayNow} • ${storyPeriodLabel(selectedPeriod, s)}',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.black,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
