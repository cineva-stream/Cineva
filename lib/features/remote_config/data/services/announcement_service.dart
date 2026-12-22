import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../../core/constants/app_constants.dart';
import '../../domain/models/announcement_config.dart';

/// Streams live `app_config/announcement` changes for both Info and Maintenance modes.
class AnnouncementService {
  AnnouncementService._();

  static const String rtdbBaseUrl =
      'https://cineva-platform-default-rtdb.asia-southeast1.firebasedatabase.app';
  static const String rtdbPath = 'app_config/announcement';
  static const String keyDismissedIds = 'announcement_dismissed_ids';

  static Box? _tryOpenBox() {
    try {
      if (Hive.isBoxOpen(AppConstants.settingsBox)) {
        return Hive.box(AppConstants.settingsBox);
      }
    } catch (_) {}
    return null;
  }

  static Set<String> getDismissedIds() {
    final box = _tryOpenBox();
    if (box == null) return const {};
    try {
      final raw = box.get(keyDismissedIds);
      if (raw is List) {
        return raw.map((e) => e.toString()).toSet();
      }
    } catch (_) {}
    return const {};
  }

  static Future<void> markInfoDismissed(String announcementId) async {
    final clean = announcementId.trim();
    if (clean.isEmpty) return;
    final box = _tryOpenBox();
    if (box == null) return;
    final existing = getDismissedIds();
    if (existing.contains(clean)) return;
    try {
      await box.put(keyDismissedIds, [clean, ...existing].take(40).toList());
    } catch (_) {}
  }

  /// Pure eligibility helper: maintenance mode always shows while active;
  /// info mode shows once per [AnnouncementConfig.announcementId].
  static bool shouldShowInfo(
    AnnouncementConfig? config, {
    Set<String>? dismissedIds,
  }) {
    if (config == null || !config.active || config.isMaintenance) return false;
    final dismissed = dismissedIds ?? getDismissedIds();
    return !dismissed.contains(config.announcementId);
  }

  static Stream<AnnouncementConfig?> watchAnnouncement() {
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      return FirebaseDatabase.instance
          .ref(rtdbPath)
          .onValue
          .map((event) {
            final val = event.snapshot.value;
            return AnnouncementConfig.fromRemoteJson(val is Map ? val : null);
          })
          .handleError((_) {});
    }

    final controller = StreamController<AnnouncementConfig?>();
    Timer? timer;

    Future<void> poll() async {
      if (controller.isClosed) return;
      final cfg = await fetchOnce();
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

  static Future<AnnouncementConfig?> fetchOnce() async {
    try {
      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 4),
          receiveTimeout: const Duration(seconds: 4),
        ),
      );
      final resp = await dio.get('$rtdbBaseUrl/$rtdbPath.json');
      if (resp.statusCode == 200 && resp.data is Map) {
        return AnnouncementConfig.fromRemoteJson(
          resp.data as Map<dynamic, dynamic>,
        );
      }
    } catch (e) {
      debugPrint('[AnnouncementService] Fetch skipped: $e');
    }
    return null;
  }
}
