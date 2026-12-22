import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:pointycastle/digests/sha256.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/app_env.dart';
import '../../domain/models/skip_intro_timing.dart';
import 'next_episode_timing_service.dart';

class SkipIntroEvaluation {
  final bool visible;
  final Duration targetPosition;
  final bool isCommunity;

  const SkipIntroEvaluation({
    required this.visible,
    required this.targetPosition,
    required this.isCommunity,
  });

  static const SkipIntroEvaluation hidden = SkipIntroEvaluation(
    visible: false,
    targetPosition: Duration.zero,
    isCommunity: false,
  );
}

/// Crowd-sourced Skip Intro service for Movies & TV Series backed by Supabase REST/RPC.
///
/// - When community timestamps exist in Supabase: shows at `introStartSeconds`
///   (0 for "end-only" marks) and jumps straight to `introEndSeconds`.
/// - When no community timestamps exist yet and the user enabled Skip Intro in Settings:
///   shows during the first 3 minutes and jumps `+1 minute` (`+60s`).
class SkipIntroTimingService {
  SkipIntroTimingService._();

  static const int defaultJumpSeconds = 60;
  static const int defaultWindowMaxSeconds = 180;
  static const int minEndSeconds = 10;
  static const int maxEndSeconds = 900; // 15:00 max

  static const String _cacheHiveKey = 'skip_intro_timing_cache_v1';
  static const String _promptedHiveKey = 'skip_intro_prompted_keys_v1';
  static const String _deviceSeedHiveKey = 'next_episode_timing_device_seed_v1';

  static final Map<String, SkipIntroTiming?> _memoryCache = {};

  static bool get isConfigured => NextEpisodeTimingService.isConfigured;

  static String formatTimestamp(int seconds) {
    final safe = seconds.clamp(0, 3599);
    final mins = (safe ~/ 60).toString().padLeft(2, '0');
    final secs = (safe % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  /// Pure evaluator computing whether the Skip Intro pill should be shown and
  /// the exact target position to seek to when tapped.
  static SkipIntroEvaluation evaluate({
    required bool enabled,
    required Duration position,
    required Duration duration,
    SkipIntroTiming? communityTiming,
    required bool dismissedForCurrentItem,
  }) {
    if (!enabled || dismissedForCurrentItem || duration.inSeconds < 120) {
      return SkipIntroEvaluation.hidden;
    }

    final posSecs = position.inSeconds;
    final durSecs = duration.inSeconds;

    if (communityTiming != null) {
      final start = communityTiming.introStartSeconds;
      final end = communityTiming.introEndSeconds.clamp(minEndSeconds, durSecs - 5);
      if (posSecs >= start && posSecs < end - 2) {
        return SkipIntroEvaluation(
          visible: true,
          targetPosition: Duration(seconds: end),
          isCommunity: true,
        );
      }
      return SkipIntroEvaluation.hidden;
    }

    if (posSecs >= 0 &&
        posSecs < defaultWindowMaxSeconds &&
        posSecs + defaultJumpSeconds < durSecs - 15) {
      return SkipIntroEvaluation(
        visible: true,
        targetPosition: Duration(seconds: posSecs + defaultJumpSeconds),
        isCommunity: false,
      );
    }

    return SkipIntroEvaluation.hidden;
  }

  static SkipIntroTiming? selectBestTiming(
    List<SkipIntroTiming> rows, {
    required String mediaType,
    required int season,
  }) {
    SkipIntroTiming? titleWide;
    for (final row in rows) {
      if (row.mediaType != mediaType) continue;
      if (mediaType == 'tv' && season > 0 && row.seasonNumber == season) {
        return row;
      }
      if (row.seasonNumber == 0) titleWide = row;
    }
    return titleWide;
  }

  static Box? _tryOpenBox() {
    try {
      if (Hive.isBoxOpen(AppConstants.settingsBox)) {
        return Hive.box(AppConstants.settingsBox);
      }
    } catch (_) {}
    return null;
  }

  static String _getOrCreateDeviceHash() {
    final box = _tryOpenBox();
    String? seed = box?.get(_deviceSeedHiveKey) as String?;
    if (seed == null || seed.length < 16) {
      final rng = Random.secure();
      final bytes = List<int>.generate(24, (_) => rng.nextInt(256));
      seed = base64UrlEncode(bytes);
      box?.put(_deviceSeedHiveKey, seed);
    }
    final digest = SHA256Digest().process(
      Uint8List.fromList(utf8.encode('cineva-skip-intro|$seed')),
    );
    return digest.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static String _promptKey(String mediaType, int tmdbId) => '${mediaType}_$tmdbId';

  static Set<String> getPromptedKeys() {
    final box = _tryOpenBox();
    final raw = box?.get(_promptedHiveKey);
    if (raw is List) {
      return raw.map((e) => e.toString()).toSet();
    }
    return const {};
  }

  static Future<void> markPrompted(String mediaType, int tmdbId) async {
    if (tmdbId <= 0) return;
    final box = _tryOpenBox();
    if (box == null) return;
    final key = _promptKey(mediaType, tmdbId);
    final existing = getPromptedKeys();
    if (existing.contains(key)) return;
    await box.put(_promptedHiveKey, [key, ...existing].take(400).toList());
  }

  static bool shouldAllowContribution({
    required String mediaType,
    required int tmdbId,
    required bool hasCommunityTiming,
    bool? configuredOverride,
    Set<String>? promptedKeysOverride,
  }) {
    if (tmdbId <= 0 || hasCommunityTiming) return false;
    final configured = configuredOverride ?? isConfigured;
    if (!configured) return false;
    final prompted = promptedKeysOverride ?? getPromptedKeys();
    return !prompted.contains(_promptKey(mediaType, tmdbId));
  }

  static SkipIntroTiming? _readCached(String mediaType, int tmdbId, int season) {
    final memKey = '${mediaType}_${tmdbId}_$season';
    if (_memoryCache.containsKey(memKey)) return _memoryCache[memKey];
    final box = _tryOpenBox();
    final raw = box?.get(_cacheHiveKey);
    if (raw is Map) {
      if (mediaType == 'tv' && season > 0) {
        final exact = SkipIntroTiming.fromJson(
          raw['${mediaType}_${tmdbId}_$season'] is Map
              ? raw['${mediaType}_${tmdbId}_$season'] as Map
              : null,
        );
        if (exact != null) return exact;
      }
      return SkipIntroTiming.fromJson(
        raw['${mediaType}_${tmdbId}_0'] is Map
            ? raw['${mediaType}_${tmdbId}_0'] as Map
            : null,
      );
    }
    return null;
  }

  static Future<void> _saveCached(SkipIntroTiming timing) async {
    final cacheKey = '${timing.mediaType}_${timing.tmdbId}_${timing.seasonNumber}';
    _memoryCache[cacheKey] = timing;
    final box = _tryOpenBox();
    if (box == null) return;
    try {
      final existing = box.get(_cacheHiveKey);
      final map = existing is Map
          ? Map<String, dynamic>.from(existing)
          : <String, dynamic>{};
      map[cacheKey] = timing.toJson();
      if (map.length > 250) {
        for (final k in map.keys.take(map.length - 250).toList()) {
          map.remove(k);
        }
      }
      await box.put(_cacheHiveKey, map);
    } catch (_) {}
  }

  static Future<SkipIntroTiming?> fetchTiming({
    required String mediaType,
    required int tmdbId,
    int season = 0,
  }) async {
    final cleanType = mediaType == 'tv' ? 'tv' : 'movie';
    final cleanSeason = cleanType == 'tv' ? season : 0;
    if (tmdbId <= 0) return null;
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
      return _readCached(cleanType, tmdbId, cleanSeason);
    }

    final cached = _readCached(cleanType, tmdbId, cleanSeason);
    if (!isConfigured) return cached;

    try {
      final baseUrl = AppEnv.supabaseUrl.replaceAll(RegExp(r'/+$'), '');
      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 4),
          receiveTimeout: const Duration(seconds: 4),
          headers: NextEpisodeTimingService.buildSupabaseHeaders(
            AppEnv.supabasePublishableKey,
          ),
        ),
      );
      final resp = await dio.get(
        '$baseUrl/rest/v1/media_skip_intros',
        queryParameters: {
          'media_type': 'eq.$cleanType',
          'tmdb_id': 'eq.$tmdbId',
          'season_number': cleanSeason > 0 ? 'in.(0,$cleanSeason)' : 'eq.0',
          'select':
              'media_type,tmdb_id,season_number,title,intro_start_seconds,intro_end_seconds,votes_count,updated_at',
        },
      );
      if (resp.statusCode == 200 && resp.data is List) {
        final rows = (resp.data as List)
            .whereType<Map>()
            .map(SkipIntroTiming.fromJson)
            .whereType<SkipIntroTiming>()
            .toList(growable: false);
        final best = selectBestTiming(
          rows,
          mediaType: cleanType,
          season: cleanSeason,
        );
        _memoryCache['${cleanType}_${tmdbId}_$cleanSeason'] = best;
        if (best != null) {
          await _saveCached(best);
        }
        return best;
      }
    } catch (e) {
      debugPrint('[SkipIntroTimingService] Fetch note: $e');
    }
    return cached;
  }

  /// Submits either an end-only timestamp (`introStartSeconds = 0`, jumping
  /// directly to `introEndSeconds` e.g. `03:12`) or a full start-to-end range.
  static Future<SkipIntroTiming?> submitTiming({
    required String mediaType,
    required int tmdbId,
    int season = 0,
    int? episode,
    required String title,
    int introStartSeconds = 0,
    required int introEndSeconds,
    bool applyToEntireSeries = true,
  }) async {
    final cleanType = mediaType == 'tv' ? 'tv' : 'movie';
    final safeStart = introStartSeconds.clamp(0, maxEndSeconds - 10);
    final safeEnd = introEndSeconds.clamp(minEndSeconds, maxEndSeconds);
    if (safeEnd <= safeStart) return null;
    final targetSeason =
        (cleanType == 'tv' && !applyToEntireSeries && season > 0) ? season : 0;

    if (!isConfigured || kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
      final local = SkipIntroTiming(
        mediaType: cleanType,
        tmdbId: tmdbId,
        seasonNumber: targetSeason,
        title: title,
        introStartSeconds: safeStart,
        introEndSeconds: safeEnd,
        votesCount: 1,
        updatedAt: DateTime.now(),
      );
      await _saveCached(local);
      await markPrompted(cleanType, tmdbId);
      return local;
    }

    try {
      final baseUrl = AppEnv.supabaseUrl.replaceAll(RegExp(r'/+$'), '');
      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 6),
          headers: NextEpisodeTimingService.buildSupabaseHeaders(
            AppEnv.supabasePublishableKey,
          ),
        ),
      );
      final resp = await dio.post(
        '$baseUrl/rest/v1/rpc/submit_skip_intro_timing',
        data: {
          'p_media_type': cleanType,
          'p_tmdb_id': tmdbId,
          'p_season_number': targetSeason,
          'p_episode_number': episode,
          'p_title': title.trim(),
          'p_intro_start_seconds': safeStart,
          'p_intro_end_seconds': safeEnd,
          'p_device_hash': _getOrCreateDeviceHash(),
        },
      );

      SkipIntroTiming? resolved;
      if (resp.statusCode == 200) {
        if (resp.data is List && (resp.data as List).isNotEmpty) {
          final first = (resp.data as List).first;
          if (first is Map) resolved = SkipIntroTiming.fromJson(first);
        } else if (resp.data is Map) {
          resolved = SkipIntroTiming.fromJson(resp.data as Map);
        }
      }
      resolved ??= SkipIntroTiming(
        mediaType: cleanType,
        tmdbId: tmdbId,
        seasonNumber: targetSeason,
        title: title,
        introStartSeconds: safeStart,
        introEndSeconds: safeEnd,
        votesCount: 1,
        updatedAt: DateTime.now(),
      );
      await _saveCached(resolved);
      await markPrompted(cleanType, tmdbId);
      return resolved;
    } catch (e) {
      debugPrint('[SkipIntroTimingService] Submit error: $e');
      return null;
    }
  }
}
