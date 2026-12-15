import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/cineva_story_models.dart';
import '../../domain/models/story_event_config.dart';
import 'story_activity_tracker.dart';

/// Hybrid event resolver for the Home screen Cineva Story banner.
///
/// Resolution priority:
/// 1. Remote override from Firebase Realtime Database (`app_config/story_event`)
///    - Uses `FirebaseDatabase.instance` on Android/iOS.
///    - Uses lightweight REST `.json` GET on Windows/Desktop.
/// 2. Automatic local calendar schedule (if remote override is absent or inactive):
///    - December 15–31 → Annual Recap (`thisYear`, `eventId: yearly_YYYY`).
///    - Days 1–5 of any month → Last Month Recap (`lastMonth`, `eventId: monthly_YYYY_MM`).
class StoryEventConfigService {
  StoryEventConfigService._();

  static const String rtdbBaseUrl =
      'https://cineva-platform-default-rtdb.asia-southeast1.firebasedatabase.app';
  static const String rtdbPath = 'app_config/story_event';

  /// Pure function computing the automatic local calendar event for [now].
  static StoryEventConfig? computeLocalCalendarEvent(DateTime now) {
    // Annual wrap-up window: Dec 15 - Dec 31
    if (now.month == 12 && now.day >= 15) {
      final year = now.year;
      return StoryEventConfig(
        eventId: 'yearly_$year',
        period: StoryPeriod.thisYear,
        isRemoteOverride: false,
        titleId: 'Perjalanan Sinema $year-mu Siap!',
        subtitleId: 'Lihat tontonan, pencarian & total jam layarmu sepanjang $year.',
        titleEn: 'Your $year Cinema Story is Ready!',
        subtitleEn: 'Relive your top titles, searches & watch time from $year.',
        titleHi: 'आपकी $year सिनेमा स्टोरी तैयार है!',
        subtitleHi: '$year की आपकी पसंदीदा फ़िल्में, खोज और कुल समय देखें।',
      );
    }

    // Monthly recap window: Days 1 - 5 of each month (recaps previous month)
    if (now.day >= 1 && now.day <= 5) {
      final prevMonthDate = DateTime(now.year, now.month - 1, 1);
      final ymKey =
          '${prevMonthDate.year}_${prevMonthDate.month.toString().padLeft(2, '0')}';
      final monthId = _monthNameId(prevMonthDate.month);
      final monthEn = _monthNameEn(prevMonthDate.month);
      final monthHi = _monthNameHi(prevMonthDate.month);

      return StoryEventConfig(
        eventId: 'monthly_$ymKey',
        period: StoryPeriod.lastMonth,
        isRemoteOverride: false,
        titleId: 'Recap $monthId-mu Sudah Siap!',
        subtitleId: 'Lihat film favorit, pencarian & durasi nontonmu bulan lalu.',
        titleEn: 'Your $monthEn Recap is Ready!',
        subtitleEn: 'Check out your favorite watches, searches & hours from $monthEn.',
        titleHi: 'आपका $monthHi रीकैप तैयार है!',
        subtitleHi: 'पिछले महीने की पसंदीदा फ़िल्में, खोज और समय देखें।',
      );
    }

    return null;
  }

  /// Resolves the active event combining remote override and local calendar.
  /// Returns `null` if no event is active or if the resolved event was already dismissed.
  static Future<StoryEventConfig?> resolveActiveEvent({
    DateTime? now,
    Future<Map<dynamic, dynamic>?> Function()? remoteFetcher,
    Set<String>? dismissedIds,
  }) async {
    final currentNow = now ?? DateTime.now();
    final dismissed = dismissedIds ?? StoryActivityTracker.getDismissedEventIds();

    // 1. Check remote override from Firebase RTDB
    Map<dynamic, dynamic>? remoteMap;
    try {
      remoteMap = await (remoteFetcher != null
          ? remoteFetcher()
          : _fetchRemoteEventJson());
    } catch (e) {
      debugPrint('[StoryEventConfigService] Remote fetch skipped: $e');
    }

    // If remote explicitly sets active: false AND suppressLocal: true, honor suppression
    if (remoteMap != null &&
        remoteMap['active'] == false &&
        remoteMap['suppressLocal'] == true) {
      return null;
    }

    final remoteConfig = StoryEventConfig.fromRemoteJson(remoteMap);
    if (remoteConfig != null) {
      if (dismissed.contains(remoteConfig.eventId)) return null;
      return remoteConfig;
    }

    // 2. Fall back to automatic local calendar schedule
    final localConfig = computeLocalCalendarEvent(currentNow);
    if (localConfig == null) return null;
    if (dismissed.contains(localConfig.eventId)) return null;
    return localConfig;
  }

  static Future<Map<dynamic, dynamic>?> _fetchRemoteEventJson() async {
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      try {
        final snapshot = await FirebaseDatabase.instance
            .ref(rtdbPath)
            .get()
            .timeout(const Duration(seconds: 4));
        if (snapshot.exists && snapshot.value is Map) {
          return snapshot.value as Map<dynamic, dynamic>;
        }
        return null;
      } catch (_) {
        // Fall through to REST fallback below
      }
    }

    // Windows / Desktop / fallback: lightweight REST GET
    try {
      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 4),
          receiveTimeout: const Duration(seconds: 4),
        ),
      );
      final resp = await dio.get('$rtdbBaseUrl/$rtdbPath.json');
      if (resp.statusCode == 200 && resp.data is Map) {
        return resp.data as Map<dynamic, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  static String _monthNameId(int month) {
    const names = [
      'Januari',
      'Februari',
      'Maret',
      'April',
      'Mei',
      'Juni',
      'Juli',
      'Agustus',
      'September',
      'Oktober',
      'November',
      'Desember',
    ];
    return names[(month - 1).clamp(0, 11)];
  }

  static String _monthNameEn(int month) {
    const names = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return names[(month - 1).clamp(0, 11)];
  }

  static String _monthNameHi(int month) {
    const names = [
      'जनवरी',
      'फ़रवरी',
      'मार्च',
      'अप्रैल',
      'मई',
      'जून',
      'जुलाई',
      'अगस्त',
      'सितंबर',
      'अक्टूबर',
      'नवंबर',
      'दिसंबर',
    ];
    return names[(month - 1).clamp(0, 11)];
  }
}

/// Manages active Home banner event state with live Firebase RTDB listening
/// and instant dismissal support.
class StoryEventBannerNotifier
    extends StateNotifier<AsyncValue<StoryEventConfig?>> {
  StreamSubscription<DatabaseEvent>? _rtdbSub;

  StoryEventBannerNotifier() : super(const AsyncValue.loading()) {
    refresh();
    _attachLiveListener();
  }

  void _attachLiveListener() {
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (!(Platform.isAndroid || Platform.isIOS)) return;
    try {
      _rtdbSub = FirebaseDatabase.instance
          .ref(StoryEventConfigService.rtdbPath)
          .onValue
          .listen((event) async {
            final raw = event.snapshot.value;
            final remoteMap = raw is Map ? raw : null;
            final resolved = await StoryEventConfigService.resolveActiveEvent(
              remoteFetcher: () async => remoteMap,
            );
            if (mounted) {
              state = AsyncValue.data(resolved);
            }
          }, onError: (_) {});
    } catch (_) {}
  }

  Future<void> refresh() async {
    try {
      final event = await StoryEventConfigService.resolveActiveEvent();
      if (mounted) {
        state = AsyncValue.data(event);
      }
    } catch (_) {
      if (mounted) {
        state = const AsyncValue.data(null);
      }
    }
  }

  Future<void> dismissCurrent() async {
    final current = state.valueOrNull;
    if (current != null) {
      await StoryActivityTracker.dismissEvent(current.eventId);
    }
    if (mounted) {
      state = const AsyncValue.data(null);
    }
  }

  @override
  void dispose() {
    _rtdbSub?.cancel();
    super.dispose();
  }
}

final storyEventBannerProvider =
    StateNotifierProvider<StoryEventBannerNotifier, AsyncValue<StoryEventConfig?>>(
      (ref) => StoryEventBannerNotifier(),
    );
