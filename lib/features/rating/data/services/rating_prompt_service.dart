import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/platform/device_form_factor.dart';
import '../../../feedback/data/feedback_service.dart';
import '../../domain/models/rating_prompt_config.dart';

/// Service fetching realtime `app_config/rating_prompt`, managing 1× display /
/// 24-hour snooze / permanent dismissal per `promptId`, and submitting half-star
/// ratings (`0.5–5.0`) + optional suggestions to Google Sheets & Telegram.
class RatingPromptService {
  RatingPromptService._();

  static const String rtdbBaseUrl =
      'https://cineva-platform-default-rtdb.asia-southeast1.firebasedatabase.app';
  static const String rtdbConfigPath = 'app_config/rating_prompt';
  static const String rtdbRatingsFeedPath = 'app_ratings_feed';

  static const String keyDonePromptIds = 'rating_prompt_done_ids';
  static const String keySnoozeMap = 'rating_prompt_snooze_map';

  /// Reference count of currently mounted full-screen player screens so the global
  /// bottom sheet listener NEVER opens on top of an active video player.
  static int _activePlayerScreensCount = 0;
  static bool get isPlayerScreenActive => _activePlayerScreensCount > 0;

  /// Tracks prompt IDs already shown during the current app session (whether via
  /// bottom sheet or PlayerScreen side panel) so the user is never double-prompted.
  static final Set<String> _sessionShownPromptIds = <String>{};

  static bool wasPromptShownInSession(String promptId) =>
      _sessionShownPromptIds.contains(promptId.trim());

  static void markPromptShownInSession(String promptId) {
    final clean = promptId.trim();
    if (clean.isNotEmpty) _sessionShownPromptIds.add(clean);
  }

  static void registerPlayerScreenActive() {
    _activePlayerScreensCount++;
  }

  static void unregisterPlayerScreenActive() {
    if (_activePlayerScreensCount > 0) {
      _activePlayerScreensCount--;
    }
  }

  static Box? _tryOpenBox() {
    try {
      if (Hive.isBoxOpen(AppConstants.settingsBox)) {
        return Hive.box(AppConstants.settingsBox);
      }
    } catch (_) {}
    return null;
  }

  static Set<String> getCompletedPromptIds() {
    final box = _tryOpenBox();
    if (box == null) return const {};
    try {
      final raw = box.get(keyDonePromptIds);
      if (raw is List) {
        return raw.map((e) => e.toString()).toSet();
      }
    } catch (_) {}
    return const {};
  }

  static Future<void> markPromptDone(String promptId) async {
    final clean = promptId.trim();
    if (clean.isEmpty) return;
    final box = _tryOpenBox();
    if (box == null) return;
    final current = getCompletedPromptIds();
    if (current.contains(clean)) return;
    try {
      await box.put(keyDonePromptIds, [clean, ...current].take(40).toList());
    } catch (_) {}
  }

  static DateTime? getSnoozedUntil(String promptId) {
    final box = _tryOpenBox();
    if (box == null) return null;
    try {
      final raw = box.get(keySnoozeMap);
      if (raw is Map && raw[promptId] != null) {
        return DateTime.tryParse(raw[promptId].toString());
      }
    } catch (_) {}
    return null;
  }

  /// Snoozes [promptId] for 24 hours ("Nanti Saja").
  static Future<void> snoozePrompt(
    String promptId, {
    Duration duration = const Duration(hours: 24),
    DateTime? now,
  }) async {
    final clean = promptId.trim();
    if (clean.isEmpty) return;
    final box = _tryOpenBox();
    if (box == null) return;
    final until = (now ?? DateTime.now()).add(duration);
    try {
      final raw = box.get(keySnoozeMap);
      final map = raw is Map
          ? Map<String, dynamic>.from(raw)
          : <String, dynamic>{};
      map[clean] = until.toIso8601String();
      await box.put(keySnoozeMap, map);
    } catch (_) {}
  }

  /// Pure eligibility check: returns true iff [config] is active, not done, and not snoozed.
  static bool shouldShowPrompt({
    required RatingPromptConfig? config,
    required Set<String> completedIds,
    DateTime? snoozedUntil,
    DateTime? now,
  }) {
    if (config == null || !config.active) return false;
    if (completedIds.contains(config.promptId)) return false;
    final currentNow = now ?? DateTime.now();
    if (snoozedUntil != null && currentNow.isBefore(snoozedUntil)) {
      return false;
    }
    return true;
  }

  /// Streams live `app_config/rating_prompt` changes in real time so pressing
  /// "Simpan perubahan" in `cineva-admin` opens the Rating modal within 1–2s
  /// without requiring an app restart.
  static Stream<RatingPromptConfig?> watchActivePrompt() {
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      return FirebaseDatabase.instance
          .ref(rtdbConfigPath)
          .onValue
          .map((event) {
            final val = event.snapshot.value;
            final map = val is Map ? val : null;
            final cfg = RatingPromptConfig.fromRemoteJson(map);
            if (cfg == null) return null;
            final done = getCompletedPromptIds();
            final snoozed = getSnoozedUntil(cfg.promptId);
            return shouldShowPrompt(
              config: cfg,
              completedIds: done,
              snoozedUntil: snoozed,
            )
                ? cfg
                : null;
          })
          .handleError((_) {});
    }

    // Windows / Desktop fallback: initial check + gentle 15s REST poll
    final controller = StreamController<RatingPromptConfig?>();
    Timer? timer;

    Future<void> poll() async {
      if (controller.isClosed) return;
      final cfg = await resolveActivePrompt();
      if (!controller.isClosed) controller.add(cfg);
    }

    poll();
    timer = Timer.periodic(const Duration(seconds: 15), (_) => poll());
    controller.onCancel = () {
      timer?.cancel();
      controller.close();
    };
    return controller.stream;
  }

  /// Resolves the live Rating prompt from Firebase RTDB and evaluates local eligibility.
  static Future<RatingPromptConfig?> resolveActivePrompt({
    Future<Map<dynamic, dynamic>?> Function()? remoteFetcher,
    Set<String>? completedIds,
    DateTime? Function(String promptId)? snoozeLookup,
    DateTime? now,
  }) async {
    Map<dynamic, dynamic>? raw;
    try {
      raw = await (remoteFetcher != null
          ? remoteFetcher()
          : _fetchRemotePromptJson());
    } catch (e) {
      debugPrint('[RatingPromptService] Fetch skipped: $e');
    }

    final config = RatingPromptConfig.fromRemoteJson(raw);
    if (config == null) return null;

    final done = completedIds ?? getCompletedPromptIds();
    final snoozed = snoozeLookup != null
        ? snoozeLookup(config.promptId)
        : getSnoozedUntil(config.promptId);

    if (!shouldShowPrompt(
      config: config,
      completedIds: done,
      snoozedUntil: snoozed,
      now: now,
    )) {
      return null;
    }
    return config;
  }

  static Future<Map<dynamic, dynamic>?> _fetchRemotePromptJson() async {
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      try {
        final snapshot = await FirebaseDatabase.instance
            .ref(rtdbConfigPath)
            .get()
            .timeout(const Duration(seconds: 4));
        if (snapshot.exists && snapshot.value is Map) {
          return snapshot.value as Map<dynamic, dynamic>;
        }
        return null;
      } catch (_) {}
    }

    try {
      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 4),
          receiveTimeout: const Duration(seconds: 4),
        ),
      );
      final resp = await dio.get('$rtdbBaseUrl/$rtdbConfigPath.json');
      if (resp.statusCode == 200 && resp.data is Map) {
        return resp.data as Map<dynamic, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  /// Normalizes any numeric rating strictly to a 0.5 increment within `[0.5, 5.0]`.
  static double normalizeHalfStarRating(double raw) {
    final clamped = raw.clamp(0.5, 5.0);
    return (clamped * 2).round() / 2.0;
  }

  /// Submits the user's half-star rating & optional suggestion to the Google Apps Script
  /// webhook (Google Sheets `Ratings` tab + clean Telegram notification), and records
  /// a lightweight non-PII rating sample to Firebase RTDB for live dashboard averages.
  static Future<bool> submitRating({
    required String promptId,
    required double rating,
    required String suggestion,
    required String name,
    required String username,
    String? email,
    Dio? dio,
    String? webhookUrl,
  }) async {
    final normalizedRating = normalizeHalfStarRating(rating);
    final devInfo = await FeedbackService.getDeviceInfo();
    final appVer = await FeedbackService.getAppVersion();
    final nowIso = DateTime.now().toIso8601String();
    final cleanSuggestion = suggestion.trim();

    final payload = {
      'type': 'app_rating',
      'promptId': promptId.trim(),
      'rating': normalizedRating,
      'suggestion': cleanSuggestion,
      'name': name.trim().isEmpty ? 'Anonim' : name.trim(),
      'username': username.trim(),
      'email': (email ?? '').trim(),
      'deviceInfo': devInfo,
      'appVersion': appVer,
      'timestamp': nowIso,
    };

    final client = dio ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 20),
            followRedirects: true,
            maxRedirects: 5,
            validateStatus: (status) => status != null && status < 500,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
          ),
        );

    bool ok = false;
    try {
      final resp = await client.post<dynamic>(
        webhookUrl ?? FeedbackService.defaultWebhookUrl,
        data: jsonEncode(payload),
        options: Options(contentType: 'application/json'),
      );
      if (resp.statusCode != null &&
          resp.statusCode! >= 200 &&
          resp.statusCode! < 400) {
        final data = resp.data;
        if (data is Map && data['status'] == 'error') {
          ok = false;
        } else {
          ok = true;
        }
      }
    } catch (e) {
      debugPrint('[RatingPromptService] Webhook submit error: $e');
      ok = false;
    }

    if (ok) {
      await markPromptDone(promptId);
      // Best-effort non-PII rating telemetry for cineva-admin rating distribution bar
      await _recordRtdbRatingMetric(
        rating: normalizedRating,
        promptId: promptId,
        appVersion: appVer,
        createdAtIso: nowIso,
      );
    }

    return ok;
  }

  static Future<void> _recordRtdbRatingMetric({
    required double rating,
    required String promptId,
    required String appVersion,
    required String createdAtIso,
  }) async {
    final platform = kIsWeb
        ? 'Web'
        : (gIsTv
            ? 'Android TV'
            : (Platform.isAndroid
                ? 'Android'
                : (Platform.isWindows ? 'Windows' : Platform.operatingSystem)));
    final metric = {
      'rating': rating,
      'promptId': promptId,
      'appVersion': appVersion,
      'platform': platform,
      'createdAt': createdAtIso,
    };
    try {
      if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
        await FirebaseDatabase.instance
            .ref(rtdbRatingsFeedPath)
            .push()
            .set(metric)
            .timeout(const Duration(seconds: 4));
      } else {
        final dio = Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 4),
            receiveTimeout: const Duration(seconds: 4),
          ),
        );
        await dio.post(
          '$rtdbBaseUrl/$rtdbRatingsFeedPath.json',
          data: jsonEncode(metric),
        );
      }
    } catch (_) {
      // Non-fatal: primary record is already safely saved in Google Sheets
    }
  }
}

/// Async provider resolving whether an active Rating prompt should appear on Home.
final activeRatingPromptProvider = FutureProvider<RatingPromptConfig?>((ref) {
  return RatingPromptService.resolveActivePrompt();
});
