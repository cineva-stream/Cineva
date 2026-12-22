import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:pointycastle/digests/sha256.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/app_env.dart';
import '../../domain/models/next_episode_timing.dart';

/// Crowd-sourced TV series Next-Episode timing service backed by Supabase REST/RPC.
///
/// Uses Supabase Publishable Key (`sb_publishable_...`) via `apikey` header
/// (with automatic legacy JWT `Authorization: Bearer` compatibility).
class NextEpisodeTimingService {
  NextEpisodeTimingService._();

  static const int defaultLeadSeconds = 45;
  static const int minLeadSeconds = 10;
  static const int maxLeadSeconds = 300;

  static const String _cacheHiveKey = 'next_episode_timing_cache_v1';
  static const String _promptedIdsHiveKey = 'next_episode_timing_prompted_ids_v1';
  static const String _deviceSeedHiveKey = 'next_episode_timing_device_seed_v1';

  static final Map<String, NextEpisodeTiming?> _memoryCache = {};

  static bool get isConfigured =>
      AppEnv.supabaseUrl.isNotEmpty && AppEnv.supabasePublishableKey.isNotEmpty;

  /// Builds Supabase REST headers compatible with both new Publishable Keys
  /// (`sb_publishable_...`) and legacy JWT `anon` keys (`eyJ...`).
  static Map<String, String> buildSupabaseHeaders(String publishableKey) {
    final cleanKey = publishableKey.trim();
    return {
      'apikey': cleanKey,
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (cleanKey.startsWith('eyJ')) 'Authorization': 'Bearer $cleanKey',
    };
  }

  /// Resolves the effective lead window (seconds before end) for showing the
  /// Auto-Next card: community timing if available, otherwise [defaultLeadSeconds] (45s).
  static int resolveEffectiveLeadSeconds(NextEpisodeTiming? communityTiming) {
    if (communityTiming == null) return defaultLeadSeconds;
    return communityTiming.secondsBeforeEnd.clamp(
      minLeadSeconds,
      maxLeadSeconds,
    );
  }

  /// Picks the best timing row from Supabase results: prefers exact [season] match,
  /// falling back to series-wide (`season_number == 0`).
  static NextEpisodeTiming? selectBestTiming(
    List<NextEpisodeTiming> rows, {
    required int season,
  }) {
    NextEpisodeTiming? seriesWide;
    for (final row in rows) {
      if (row.seasonNumber == season) return row;
      if (row.seasonNumber == 0) seriesWide = row;
    }
    return seriesWide;
  }

  /// Computes seconds remaining before episode end for the 1-tap "Mark Now" button,
  /// returning `null` if outside valid bounds ([minLeadSeconds]..[maxLeadSeconds]).
  static int? computeSecondsBeforeEnd({
    required Duration position,
    required Duration duration,
  }) {
    if (duration.inSeconds <= 0) return null;
    final remaining = (duration - position).inSeconds;
    if (remaining < minLeadSeconds || remaining > maxLeadSeconds) return null;
    return remaining;
  }

  /// Formats seconds as concise readable text (e.g. `45s` or `1m 15s`).
  static String formatLeadDuration(int seconds) {
    final safe = seconds.clamp(0, 3600);
    final mins = safe ~/ 60;
    final secs = safe % 60;
    if (mins == 0) return '${secs}s';
    if (secs == 0) return '${mins}m';
    return '${mins}m ${secs}s';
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
      Uint8List.fromList(utf8.encode('cineva-next-ep|$seed')),
    );
    return digest.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static Set<int> getPromptedSeriesIds() {
    final box = _tryOpenBox();
    final raw = box?.get(_promptedIdsHiveKey);
    if (raw is List) {
      return raw.map((e) => int.tryParse(e.toString()) ?? 0).where((v) => v > 0).toSet();
    }
    return const {};
  }

  static Future<void> markSeriesPrompted(int tmdbId) async {
    if (tmdbId <= 0) return;
    final box = _tryOpenBox();
    if (box == null) return;
    final existing = getPromptedSeriesIds();
    if (existing.contains(tmdbId)) return;
    await box.put(_promptedIdsHiveKey, [tmdbId, ...existing].take(400).toList());
  }

  /// Determines whether Cineva should ask the viewer to contribute the Next-Episode
  /// timing for [tmdbId] (never prompts if Supabase already has community data).
  static bool shouldPromptForSeries({
    required int tmdbId,
    required bool hasCommunityTiming,
    bool? configuredOverride,
    Set<int>? promptedIdsOverride,
  }) {
    if (tmdbId <= 0 || hasCommunityTiming) return false;
    final configured = configuredOverride ?? isConfigured;
    if (!configured) return false;
    final prompted = promptedIdsOverride ?? getPromptedSeriesIds();
    return !prompted.contains(tmdbId);
  }

  static NextEpisodeTiming? _readCachedTiming(int tmdbId, int season) {
    final memKey = '${tmdbId}_$season';
    if (_memoryCache.containsKey(memKey)) return _memoryCache[memKey];
    final box = _tryOpenBox();
    final rawCache = box?.get(_cacheHiveKey);
    if (rawCache is Map) {
      final exact = NextEpisodeTiming.fromJson(
        rawCache['${tmdbId}_$season'] is Map
            ? rawCache['${tmdbId}_$season'] as Map
            : null,
      );
      if (exact != null) return exact;
      return NextEpisodeTiming.fromJson(
        rawCache['${tmdbId}_0'] is Map ? rawCache['${tmdbId}_0'] as Map : null,
      );
    }
    return null;
  }

  static Future<void> _saveCachedTiming(NextEpisodeTiming timing) async {
    _memoryCache['${timing.tmdbId}_${timing.seasonNumber}'] = timing;
    final box = _tryOpenBox();
    if (box == null) return;
    try {
      final existing = box.get(_cacheHiveKey);
      final map = existing is Map
          ? Map<String, dynamic>.from(existing)
          : <String, dynamic>{};
      map['${timing.tmdbId}_${timing.seasonNumber}'] = timing.toJson();
      if (map.length > 250) {
        final keysToRemove = map.keys.take(map.length - 250).toList();
        for (final k in keysToRemove) {
          map.remove(k);
        }
      }
      await box.put(_cacheHiveKey, map);
    } catch (_) {}
  }

  /// Fetches the community Next-Episode timing for a TV series from Supabase.
  /// Returns `null` when no community data exists yet for this series.
  static Future<NextEpisodeTiming?> fetchTimingForSeries({
    required int tmdbId,
    required int season,
  }) async {
    if (tmdbId <= 0) return null;
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
      return _readCachedTiming(tmdbId, season);
    }

    final cached = _readCachedTiming(tmdbId, season);
    if (!isConfigured) return cached;

    try {
      final baseUrl = AppEnv.supabaseUrl.replaceAll(RegExp(r'/+$'), '');
      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 4),
          receiveTimeout: const Duration(seconds: 4),
          headers: buildSupabaseHeaders(AppEnv.supabasePublishableKey),
        ),
      );
      final resp = await dio.get(
        '$baseUrl/rest/v1/tv_next_episode_timings',
        queryParameters: {
          'tmdb_id': 'eq.$tmdbId',
          'season_number': 'in.(0,$season)',
          'select':
              'tmdb_id,season_number,series_title,seconds_before_end,votes_count,updated_at',
        },
      );
      if (resp.statusCode == 200 && resp.data is List) {
        final rows = (resp.data as List)
            .whereType<Map>()
            .map(NextEpisodeTiming.fromJson)
            .whereType<NextEpisodeTiming>()
            .toList(growable: false);
        final best = selectBestTiming(rows, season: season);
        _memoryCache['${tmdbId}_$season'] = best;
        if (best != null) {
          await _saveCachedTiming(best);
        }
        return best;
      }
    } catch (e) {
      debugPrint('[NextEpisodeTimingService] Fetch note: $e');
    }
    return cached;
  }

  /// Submits a user's timing contribution to Supabase via the validated median RPC.
  static Future<NextEpisodeTiming?> submitTiming({
    required int tmdbId,
    required int season,
    int? episode,
    required String seriesTitle,
    required int secondsBeforeEnd,
    bool applyToEntireSeries = true,
    int? episodeDurationSeconds,
  }) async {
    final clamped = secondsBeforeEnd.clamp(minLeadSeconds, maxLeadSeconds);
    final targetSeason = applyToEntireSeries ? 0 : season;

    if (!isConfigured || kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
      final local = NextEpisodeTiming(
        tmdbId: tmdbId,
        seasonNumber: targetSeason,
        seriesTitle: seriesTitle,
        secondsBeforeEnd: clamped,
        votesCount: 1,
        updatedAt: DateTime.now(),
      );
      await _saveCachedTiming(local);
      await markSeriesPrompted(tmdbId);
      return local;
    }

    try {
      final baseUrl = AppEnv.supabaseUrl.replaceAll(RegExp(r'/+$'), '');
      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 6),
          headers: buildSupabaseHeaders(AppEnv.supabasePublishableKey),
        ),
      );
      final resp = await dio.post(
        '$baseUrl/rest/v1/rpc/submit_next_episode_timing',
        data: {
          'p_tmdb_id': tmdbId,
          'p_season_number': targetSeason,
          'p_episode_number': episode,
          'p_series_title': seriesTitle.trim(),
          'p_seconds_before_end': clamped,
          'p_episode_duration_seconds': episodeDurationSeconds,
          'p_device_hash': _getOrCreateDeviceHash(),
        },
      );

      NextEpisodeTiming? resolved;
      if (resp.statusCode == 200) {
        if (resp.data is List && (resp.data as List).isNotEmpty) {
          final first = (resp.data as List).first;
          if (first is Map) resolved = NextEpisodeTiming.fromJson(first);
        } else if (resp.data is Map) {
          resolved = NextEpisodeTiming.fromJson(resp.data as Map);
        }
      }
      resolved ??= NextEpisodeTiming(
        tmdbId: tmdbId,
        seasonNumber: targetSeason,
        seriesTitle: seriesTitle,
        secondsBeforeEnd: clamped,
        votesCount: 1,
        updatedAt: DateTime.now(),
      );
      await _saveCachedTiming(resolved);
      await markSeriesPrompted(tmdbId);
      return resolved;
    } catch (e) {
      debugPrint('[NextEpisodeTimingService] Submit error: $e');
      return null;
    }
  }
}
