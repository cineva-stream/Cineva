import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/localization/app_language_provider.dart';
import 'app_colors.dart';

/// Warning modal displayed when the user enables Light Theme (explicitly or
/// via System Default while the device is in light mode).
class LightThemeWarningDialog extends ConsumerWidget {
  final VoidCallback? onReportTap;

  const LightThemeWarningDialog({
    super.key,
    this.onReportTap,
  });

  static Future<void> show(
    BuildContext context, {
    VoidCallback? onReportTap,
  }) {
    return showDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierColor: Colors.black.withValues(
        alpha: AppColors.isLight ? 0.38 : 0.7,
      ),
      builder: (_) => LightThemeWarningDialog(onReportTap: onReportTap),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appStringsProvider);

    return AlertDialog(
      key: const Key('light_theme_dev_warning_dialog'),
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
      contentPadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.warning_amber_rounded,
              color: AppColors.primary,
              size: 28,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            s.themeLightDevWarningTitle,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              color: AppColors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            s.themeLightDevWarningMessage,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              color: AppColors.textSecondary,
              fontSize: 13.5,
              height: 1.5,
            ),
          ),
        ],
      ),
      actionsAlignment: MainAxisAlignment.end,
      actions: [
        TextButton(
          key: const Key('light_theme_warning_ok_btn'),
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
          child: Text(
            s.themeLightDevWarningOkBtn,
            style: GoogleFonts.plusJakartaSans(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
              fontSize: 13.5,
            ),
          ),
        ),
        ElevatedButton(
          key: const Key('light_theme_warning_report_btn'),
          onPressed: () {
            Navigator.of(context, rootNavigator: true).pop();
            if (onReportTap != null) {
              onReportTap!();
            } else {
              context.push('/feedback');
            }
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.black,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Text(
            s.feedbackMenuTitle,
            style: GoogleFonts.plusJakartaSans(
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
            ),
          ),
        ),
      ],
    );
  }
}
