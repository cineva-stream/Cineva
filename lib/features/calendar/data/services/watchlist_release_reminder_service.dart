import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/app_env.dart';
import '../../../../core/localization/app_language_provider.dart';
import '../../../settings/data/settings_service.dart';
import '../../../watchlist/data/watchlist_repository.dart';
import '../datasources/calendar_remote_datasource.dart';
import '../datasources/upcoming_remote_datasource.dart';
import '../models/airing_show_model.dart';
import '../models/upcoming_media_model.dart';

class WatchlistReleaseMatch {
  final int id;
  final String title;
  final String mediaType;
  final String? posterPath;
  final String dedupKey;
  final bool isEpisode;

  const WatchlistReleaseMatch({
    required this.id,
    required this.title,
    required this.mediaType,
    this.posterPath,
    required this.dedupKey,
    required this.isEpisode,
  });

  String get deepLink =>
      mediaType == 'tv' ? 'cineva://tv/$id' : 'cineva://movie/$id';

  String get routerPath => mediaType == 'tv' ? '/tv/$id' : '/movie/$id';
}

/// Active in-app release reminders for desktop/non-Android sessions.
final todayWatchlistReleasesProvider =
    StateProvider<List<WatchlistReleaseMatch>>((ref) => const []);

/// Checks today's TMDB airing & upcoming releases against the user's Watchlist
/// and delivers local reminders (Android native notification / Windows in-app banner).
class WatchlistReleaseReminderService {
  WatchlistReleaseReminderService._();

  static const MethodChannel _channel = MethodChannel(
    'com.cinevagroup.cinevastream/release_notifications',
  );
  static const String _notifiedKeysHiveKey = 'watchlist_release_notified_keys';

  static DateTime? _lastCheckedAt;
  static bool _isChecking = false;

  static String formatDateKey(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Pure matcher returning Watchlist titles releasing today that have not been notified yet.
  static List<WatchlistReleaseMatch> findTodayWatchlistReleases({
    required List<WatchlistItem> watchlist,
    required List<AiringShowModel> airingToday,
    required List<UpcomingMediaModel> upcoming,
    required Set<String> notifiedKeys,
    DateTime? now,
  }) {
    if (watchlist.isEmpty) return const [];
    final todayStr = formatDateKey(now ?? DateTime.now());

    final watchlistMap = <String, WatchlistItem>{
      for (final item in watchlist) '${item.type}_${item.id}': item,
    };

    final seenMedia = <String>{};
    final matches = <WatchlistReleaseMatch>[];

    for (final show in airingToday) {
      final mediaKey = 'tv_${show.id}';
      final wl = watchlistMap[mediaKey];
      if (wl == null || !seenMedia.add(mediaKey)) continue;
      final dedupKey = '${mediaKey}_$todayStr';
      if (notifiedKeys.contains(dedupKey)) continue;
      matches.add(
        WatchlistReleaseMatch(
          id: show.id,
          title: show.name.isNotEmpty ? show.name : wl.title,
          mediaType: 'tv',
          posterPath: show.posterPath ?? wl.posterPath,
          dedupKey: dedupKey,
          isEpisode: true,
        ),
      );
    }

    for (final item in upcoming) {
      if (item.releaseDate.trim() != todayStr) continue;
      final mediaKey = '${item.mediaType}_${item.id}';
      final wl = watchlistMap[mediaKey];
      if (wl == null || !seenMedia.add(mediaKey)) continue;
      final dedupKey = '${mediaKey}_$todayStr';
      if (notifiedKeys.contains(dedupKey)) continue;
      matches.add(
        WatchlistReleaseMatch(
          id: item.id,
          title: item.title.isNotEmpty ? item.title : wl.title,
          mediaType: item.mediaType,
          posterPath: item.posterPath ?? wl.posterPath,
          dedupKey: dedupKey,
          isEpisode: item.isTv,
        ),
      );
    }

    return matches;
  }

  static Set<String> getNotifiedKeys() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return const {};
      final raw = Hive.box(AppConstants.settingsBox).get(_notifiedKeysHiveKey);
      if (raw is List) {
        return raw.map((e) => e.toString()).toSet();
      }
      return const {};
    } catch (_) {
      return const {};
    }
  }

  static Future<void> markKeysNotified(Iterable<String> keys) async {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      final cutoff = DateTime.now().subtract(const Duration(days: 7));
      final updated = <String>{...getNotifiedKeys(), ...keys}
          .where((k) {
            final parts = k.split('_');
            if (parts.length < 3) return false;
            final parsed = DateTime.tryParse(parts.last);
            return parsed == null || !parsed.isBefore(cutoff);
          })
          .toList(growable: false);
      await Hive.box(AppConstants.settingsBox).put(_notifiedKeysHiveKey, updated);
    } catch (_) {}
  }

  /// Mirrors current Watchlist, preference toggle, and language to Android's native
  /// WorkManager worker so release notifications also arrive while the app is closed.
  static Future<void> syncNativeBackgroundData({
    List<WatchlistItem>? watchlistOverride,
  }) async {
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (!Platform.isAndroid) return;
    try {
      final items = watchlistOverride ?? WatchlistRepository().getAll();
      final compact = items
          .map((e) => {'id': e.id, 'title': e.title, 'type': e.type})
          .toList(growable: false);
      await _channel.invokeMethod('syncBackgroundWatchlist', {
        'enabled': SettingsService.getReleaseRemindersEnabled(),
        'lang': SettingsService.getAppLanguage(),
        'tmdbToken': AppEnv.tmdbAccessToken,
        'tmdbApiKey': AppEnv.tmdbApiKey,
        'watchlistJson': jsonEncode(compact),
        'notifiedKeys': getNotifiedKeys().toList(growable: false),
      });
    } catch (e) {
      debugPrint('[WatchlistReleaseReminder] Native sync note: $e');
    }
  }

  static Future<void> checkAndNotify(WidgetRef ref) async {
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) return;
    await syncNativeBackgroundData();
    if (!SettingsService.getReleaseRemindersEnabled()) return;
    if (_isChecking) return;

    final now = DateTime.now();
    if (_lastCheckedAt != null &&
        now.difference(_lastCheckedAt!).inMinutes < 30) {
      return;
    }

    _isChecking = true;
    try {
      final watchlist = WatchlistRepository().getAll();
      if (watchlist.isEmpty) {
        _lastCheckedAt = now;
        return;
      }

      final lang = ref.read(appLanguageProvider);
      final strings = ref.read(appStringsProvider);
      final today = DateTime(now.year, now.month, now.day);
      final todayStr = formatDateKey(today);

      final results = await Future.wait([
        CalendarRemoteDataSource()
            .getAiringShowsForDate(
              date: today,
              category: 'all',
              language: lang.tmdbLanguageCode,
            )
            .catchError((_) => <AiringShowModel>[]),
        UpcomingRemoteDataSource()
            .getUpcomingMedia(
              category: 'all',
              language: lang.tmdbLanguageCode,
              targetDate: todayStr,
            )
            .catchError((_) => <UpcomingMediaModel>[]),
      ]);

      final airingToday = results[0] as List<AiringShowModel>;
      final upcoming = results[1] as List<UpcomingMediaModel>;
      final matches = findTodayWatchlistReleases(
        watchlist: watchlist,
        airingToday: airingToday,
        upcoming: upcoming,
        notifiedKeys: getNotifiedKeys(),
        now: today,
      );

      _lastCheckedAt = now;
      if (matches.isEmpty) return;

      if (Platform.isAndroid) {
        final deliveredKeys = <String>[];
        for (final match in matches.take(3)) {
          final body = match.isEpisode
              ? strings.releaseReminderEpisodeBody(match.title)
              : strings.releaseReminderMovieBody(match.title);
          try {
            await _channel.invokeMethod('showReleaseNotification', {
              'id': (match.id ^ match.mediaType.hashCode) & 0x7FFFFFFF,
              'title': strings.releaseReminderNotifTitle,
              'body': body,
              'deepLink': match.deepLink,
              'dedupKey': match.dedupKey,
            });
            deliveredKeys.add(match.dedupKey);
          } catch (e) {
            debugPrint('[WatchlistReleaseReminder] Native notify note: $e');
          }
        }
        if (deliveredKeys.isNotEmpty) {
          await markKeysNotified(deliveredKeys);
        }
      } else {
        ref.read(todayWatchlistReleasesProvider.notifier).state = matches;
      }
    } catch (e) {
      debugPrint('[WatchlistReleaseReminder] Check error: $e');
    } finally {
      _isChecking = false;
    }
  }
}
