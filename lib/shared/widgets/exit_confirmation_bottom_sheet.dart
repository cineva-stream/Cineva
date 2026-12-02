import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/cineva_tokens.dart';
import '../../core/localization/app_language_provider.dart';
import '../../core/platform/edge_to_edge.dart';
import 'tv_focusable.dart';

/// Smooth, elegant bottom sheet for confirming app exit when the user
/// presses the back button on the Home (Beranda) screen.
class ExitConfirmationBottomSheet extends ConsumerWidget {
  const ExitConfirmationBottomSheet({super.key});

  static bool _isShowing = false;

  /// Displays the exit confirmation bottom sheet with a smooth slide & fade animation.
  static Future<bool?> show(BuildContext context) async {
    if (_isShowing) return null;
    _isShowing = true;
    try {
      return await showModalBottomSheet<bool>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.75),
        builder: (ctx) => const ExitConfirmationBottomSheet(),
      );
    } finally {
      _isShowing = false;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appStringsProvider);
    final bottomInset = CinevaEdgeToEdge.scrollBottomPadding(context, extra: 20);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isCompact = screenWidth < 360;

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Container(
          padding: EdgeInsets.fromLTRB(24, 12, 24, bottomInset),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(CinevaTokens.radiusSheet),
            ),
            border: Border(
              top: BorderSide(
                color: AppColors.hairline,
                width: 1,
              ),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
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
              const SizedBox(height: CinevaTokens.s20),

              // Quiet monochrome icon indicator (zero glow)
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColors.hairline,
                    width: 1.0,
                  ),
                ),
                child: const Icon(
                  Iconsax.logout,
                  color: AppColors.textPrimary,
                  size: 22,
                ),
              ),
              const SizedBox(height: CinevaTokens.s16),

              // Title
              Text(
                s.dialogExitTitle,
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: isCompact ? 18 : 20,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 8),

              // Message
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  s.dialogExitMessage,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: isCompact ? 12.5 : 13.5,
                    color: AppColors.textSecondary,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(height: 26),

              // Action buttons row
              Row(
                children: [
                  // Batal Button
                  Expanded(
                    child: TvFocusable(
                      autofocus: true,
                      focusedScale: 1.04,
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => Navigator.of(context).pop(false),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceVariant.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.15),
                            width: 1,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          s.dialogCancel,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),

                  // Keluar Button
                  Expanded(
                    child: TvFocusable(
                      focusedScale: 1.04,
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        Navigator.of(context).pop(true);
                        SystemNavigator.pop();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          s.dialogExit,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: Colors.black,
                          ),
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
    );
  }
}
