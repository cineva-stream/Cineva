import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

import '../../domain/models/provider_control_config.dart';

/// Live provider kill-switch, priority override, scraper URL override,
/// and anonymous daily server health telemetry (`server_health/YYYY-MM-DD`).
class ProviderControlService {
  ProviderControlService._();

  static const String rtdbBaseUrl =
      'https://cineva-platform-default-rtdb.asia-southeast1.firebasedatabase.app';
  static const String rtdbConfigPath = 'app_config/provider_control';
  static const String rtdbHealthRoot = 'server_health';

  static ProviderControlConfig _current = ProviderControlConfig.empty;
  static StreamSubscription<DatabaseEvent>? _rtdbSub;
  static Timer? _desktopPollTimer;
  static bool _listening = false;
  static bool _hasLoadedOnce = false;
  static DateTime? _lastRestFetchAt;

  static final Map<String, DateTime> _lastReportByKey = {};

  static ProviderControlConfig get current => _current;

  @visibleForTesting
  static void setConfigForTesting(ProviderControlConfig config) {
    _current = config;
    _hasLoadedOnce = true;
  }

  /// Ensures `app_config/provider_control` has been loaded at least once (and refreshes
  /// on desktop if older than 20s) so Kill-Switch & Priority apply immediately on first play.
  static Future<ProviderControlConfig> ensureFreshConfig({
    bool force = false,
  }) async {
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
      return _current;
    }
    final isDesktop = !Platform.isAndroid && !Platform.isIOS;
    final staleDesktop = isDesktop &&
        (_lastRestFetchAt == null ||
            DateTime.now().difference(_lastRestFetchAt!).inSeconds >= 20);
    if (force || !_hasLoadedOnce || staleDesktop) {
      await _refreshViaRest();
    }
    return _current;
  }

  /// Starts live synchronization of `app_config/provider_control`.
  static void startListening() {
    if (_listening || kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    _listening = true;

    if (Platform.isAndroid || Platform.isIOS) {
      try {
        _rtdbSub = FirebaseDatabase.instance
            .ref(rtdbConfigPath)
            .onValue
            .listen((event) {
              final val = event.snapshot.value;
              _current = ProviderControlConfig.fromRemoteJson(
                val is Map ? val : null,
              );
              _hasLoadedOnce = true;
            }, onError: (_) {});
        return;
      } catch (_) {}
    }

    _refreshViaRest();
    _desktopPollTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _refreshViaRest(),
    );
  }

  static Future<void> _refreshViaRest() async {
    try {
      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 3),
          receiveTimeout: const Duration(seconds: 3),
        ),
      );
      final resp = await dio.get('$rtdbBaseUrl/$rtdbConfigPath.json');
      if (resp.statusCode == 200) {
        _current = ProviderControlConfig.fromRemoteJson(
          resp.data is Map ? resp.data as Map<dynamic, dynamic> : null,
        );
        _hasLoadedOnce = true;
        _lastRestFetchAt = DateTime.now();
      }
    } catch (_) {}
  }

  static void stopListening() {
    _rtdbSub?.cancel();
    _rtdbSub = null;
    _desktopPollTimer?.cancel();
    _desktopPollTimer = null;
    _listening = false;
  }

  static String _todayKeyUtc([DateTime? now]) {
    final dt = (now ?? DateTime.now()).toUtc();
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '${dt.year}-$m-$d';
  }

  /// Records an anonymous atomic +1 increment to `server_health/YYYY-MM-DD/{providerId}/{success|fail}`.
  /// Contains zero user identity or media title metadata and is throttled per provider outcome.
  static void recordProviderOutcome({
    required String providerId,
    required bool success,
  }) {
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) return;
    final cleanId = ProviderControlConfig.normalizeProviderKey(providerId)
        .replaceAll(RegExp(r'[^a-z0-9_-]'), '');
    if (cleanId.isEmpty) return;

    final metric = success ? 'success' : 'fail';
    final throttleKey = '$cleanId:$metric';
    final now = DateTime.now();
    final prev = _lastReportByKey[throttleKey];
    if (prev != null && now.difference(prev).inSeconds < 5) return;
    _lastReportByKey[throttleKey] = now;

    final dayKey = _todayKeyUtc(now);
    final path = '$rtdbHealthRoot/$dayKey/$cleanId/$metric';

    unawaited(_incrementCounter(path));
  }

  static Future<void> _incrementCounter(String path) async {
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        await FirebaseDatabase.instance
            .ref(path)
            .set(ServerValue.increment(1))
            .timeout(const Duration(seconds: 4));
        return;
      } catch (e) {
        debugPrint('[ProviderControlService] Native health increment fallback: $e');
      }
    }

    try {
      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 4),
          receiveTimeout: const Duration(seconds: 4),
        ),
      );
      await dio.put(
        '$rtdbBaseUrl/$path.json',
        data: {'.sv': {'increment': 1}},
      );
    } catch (e) {
      debugPrint('[ProviderControlService] Health telemetry skipped: $e');
    }
  }
}
