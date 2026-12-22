import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/cineva_tokens.dart';
import '../../../../core/constants/genre_constants.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../../core/platform/edge_to_edge.dart';
import '../../../../shared/widgets/tv_focusable.dart';

/// Clean, modern bottom sheet presenting all curated genres for Movies and TV Series.
class GenreSelectionBottomSheet extends ConsumerWidget {
  const GenreSelectionBottomSheet({super.key});

  /// Displays the genre bottom sheet.
  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(
        alpha: AppColors.isLight ? 0.38 : 0.75,
      ),
      builder: (ctx) => const GenreSelectionBottomSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appStringsProvider);
    final activeGenre = ref.watch(selectedHomeGenreProvider);
    final bottomInset = CinevaEdgeToEdge.scrollBottomPadding(context, extra: 16);

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 620,
          maxHeight: MediaQuery.of(context).size.height * 0.78,
        ),
        child: Container(
          padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(CinevaTokens.radiusSheet),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.borderFocused,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: CinevaTokens.s16),

              // Header
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.tr('Pilih Genre', 'Select Genre', 'शैली चुनें'),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.tr(
                            'Saring film dan serial TV sesuai selera',
                            'Filter movies and TV series by genre',
                            'शैली के अनुसार फ़िल्में और टीवी सीरीज़ फ़िल्टर करें',
                          ),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (activeGenre.id != 'all')
                    TvFocusable(
                      focusedScale: 1.05,
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        ref.read(selectedHomeGenreProvider.notifier).state = GenreConstants.filters.first;
                        Navigator.pop(context);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        child: Text(
                          s.tr('Reset', 'Reset', 'रीसेट'),
                          style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),

              // Grid / Wrap of all genres
              Flexible(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: GenreConstants.filters.map((genre) {
                      final isSelected = activeGenre.id == genre.id;
                      return TvFocusable(
                        autofocus: isSelected,
                        focusedScale: 1.05,
                        borderRadius: BorderRadius.circular(16),
                        onTap: () {
                          ref.read(selectedHomeGenreProvider.notifier).state = genre;
                          Navigator.pop(context);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.surfaceVariant,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.hairline,
                              width: 1,
                            ),
                            boxShadow: isSelected
                                ? [
                                    BoxShadow(
                                      color: AppColors.primary.withValues(alpha: 0.35),
                                      blurRadius: 10,
                                      offset: const Offset(0, 3),
                                    ),
                                  ]
                                : null,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (genre.icon != null) ...[
                                Icon(
                                  genre.icon,
                                  size: 16,
                                  color: isSelected ? Colors.black : AppColors.textSecondary,
                                ),
                                const SizedBox(width: 8),
                              ],
                              Text(
                                genre.getLocalizedLabel(s.isIndonesian, s.language),
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13,
                                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                                  color: isSelected ? Colors.black : AppColors.textPrimary,
                                ),
                              ),
                              if (isSelected) ...[
                                const SizedBox(width: 6),
                                const Icon(Icons.check_rounded, size: 16, color: Colors.black),
                              ],
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
