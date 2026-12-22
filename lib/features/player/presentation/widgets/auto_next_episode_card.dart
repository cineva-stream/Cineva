import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../shared/widgets/tv_focusable.dart';
import '../../../download/data/services/offline_artwork_cache_service.dart';
import '../../domain/models/next_episode_candidate.dart';

/// Floating Netflix/Cinema-style Auto-Next Episode preview card anchored
/// bottom-right on [PlayerScreen] during the final 30s (10s countdown bar).
class AutoNextEpisodeCard extends StatelessWidget {
  final NextEpisodeCandidate candidate;
  final int? countdownSeconds;
  final int totalCountdownSeconds;
  final AppStrings s;
  final VoidCallback onPlayNow;
  final VoidCallback onCancel;
  final VoidCallback? onSetTiming;

  const AutoNextEpisodeCard({
    super.key,
    required this.candidate,
    required this.countdownSeconds,
    this.totalCountdownSeconds = 10,
    required this.s,
    required this.onPlayNow,
    required this.onCancel,
    this.onSetTiming,
  });

  @override
  Widget build(BuildContext context) {
    final isCountingDown = countdownSeconds != null && countdownSeconds! > 0;
    final progress = isCountingDown
        ? ((totalCountdownSeconds - countdownSeconds!) / totalCountdownSeconds)
            .clamp(0.05, 1.0)
        : 0.0;

    return Container(
      width: 298,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.hairline,
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: AppColors.isLight ? 0.16 : 0.75,
            ),
            blurRadius: 24,
            spreadRadius: 2,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.1),
            blurRadius: 16,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: TvFocusable(
                      key: const Key('auto_next_play_tap'),
                      autofocus: isCountingDown,
                      onTap: onPlayNow,
                      borderRadius: BorderRadius.circular(10),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(9),
                            child: SizedBox(
                              width: 86,
                              height: 50,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  OfflineAwareArtworkImage(
                                    localPath: candidate.localStillPath,
                                    remoteTmdbPath: candidate.stillPath,
                                    remoteSize: ApiConstants.backdropSmall,
                                  ),
                                  ColoredBox(
                                    color: Colors.black.withValues(alpha: 0.28),
                                  ),
                                  const Center(
                                    child: Icon(
                                      Icons.play_circle_fill_rounded,
                                      color: Colors.white,
                                      size: 26,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        'S${candidate.season} · E${candidate.episode}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.jetBrainsMono(
                                          color: AppColors.primary,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    if (candidate.isOffline) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 5,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.subtleFillStrong,
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          'OFFLINE',
                                          style: GoogleFonts.jetBrainsMono(
                                            color: AppColors.textSecondary,
                                            fontSize: 8.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  candidate.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    color: AppColors.textPrimary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isCountingDown
                                      ? s.tr(
                                          'Berikutnya dalam ${countdownSeconds}d',
                                          'Next in ${countdownSeconds}s',
                                          'अगला ${countdownSeconds}s में',
                                        )
                                      : s.tr(
                                          'Episode berikutnya',
                                          'Next episode',
                                          'अगला एपिसोड',
                                        ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    color: AppColors.textSecondary,
                                    fontSize: 11,
                                  ),
                                ),
                                if (onSetTiming != null) ...[
                                  const SizedBox(height: 3),
                                  GestureDetector(
                                    key: const Key('auto_next_set_timing_link'),
                                    onTap: onSetTiming,
                                    child: Text(
                                      s.nextEpTimingChip,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        color: AppColors.primary,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  TvFocusable(
                    key: const Key('auto_next_close_btn'),
                    onTap: onCancel,
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        Icons.close_rounded,
                        color: AppColors.textSecondary,
                        size: 18,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (isCountingDown)
              LinearProgressIndicator(
                value: progress,
                minHeight: 2.5,
                backgroundColor: AppColors.hairline,
                valueColor: AlwaysStoppedAnimation<Color>(
                  AppColors.primary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
