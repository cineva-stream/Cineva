import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../data/services/watchlist_release_reminder_service.dart';

/// Compact in-app reminder strip shown on desktop when Watchlist titles release today.
class WatchlistReleaseBanner extends ConsumerWidget {
  const WatchlistReleaseBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final matches = ref.watch(todayWatchlistReleasesProvider);
    if (matches.isEmpty) return const SizedBox.shrink();

    final s = ref.watch(appStringsProvider);
    final first = matches.first;
    final body = first.isEpisode
        ? s.releaseReminderEpisodeBody(first.title)
        : s.releaseReminderMovieBody(first.title);
    final extraCount = matches.length - 1;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            WatchlistReleaseReminderService.markKeysNotified([first.dedupKey]);
            ref.read(todayWatchlistReleasesProvider.notifier).state =
                matches.where((m) => m.dedupKey != first.dedupKey).toList();
            context.push(first.routerPath);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.notifications_active_rounded,
                    color: AppColors.primary,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        extraCount > 0
                            ? '${s.releaseReminderBannerTitle} (+$extraCount)'
                            : s.releaseReminderBannerTitle,
                        style: TextStyle(
                          color: AppColors.primary,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        body,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () {
                    WatchlistReleaseReminderService.markKeysNotified(
                      matches.map((m) => m.dedupKey),
                    );
                    ref.read(todayWatchlistReleasesProvider.notifier).state =
                        const [];
                  },
                  icon: Icon(
                    Icons.close_rounded,
                    color: AppColors.textMuted,
                    size: 18,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
