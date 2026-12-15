import 'package:hive_flutter/hive_flutter.dart';

import '../../../../core/constants/app_constants.dart';
import '../../domain/models/cineva_story_models.dart';

/// Lightweight, privacy-first local activity logger for Cineva Story.
///
/// Stores capped search query timestamps and watch session timestamps inside
/// `settingsBox` (Hive) and supports lossless merge during Backup & Restore.
class StoryActivityTracker {
  StoryActivityTracker._();

  static const String keySearchLog = 'story_search_activity_log';
  static const String keyWatchSessions = 'story_watch_session_log';
  static const String keyDismissedEvents = 'story_dismissed_event_ids';

  static const int maxSearchEntries = 500;
  static const int maxWatchSessions = 1000;

  static Box? _tryOpenBox() {
    try {
      if (Hive.isBoxOpen(AppConstants.settingsBox)) {
        return Hive.box(AppConstants.settingsBox);
      }
    } catch (_) {}
    return null;
  }

  /// Records a search query along with its timestamp (capped at [maxSearchEntries]).
  static Future<void> recordSearch(
    String query, {
    DateTime? timestamp,
  }) async {
    final clean = query.trim();
    if (clean.length < 2) return;
    final box = _tryOpenBox();
    if (box == null) return;

    final now = timestamp ?? DateTime.now();
    final existing = getSearchLogs();

    // Prevent accidental double-tap duplicate within 30 seconds for identical query
    if (existing.isNotEmpty) {
      final latest = existing.first;
      if (latest.query.toLowerCase() == clean.toLowerCase() &&
          now.difference(latest.timestamp).abs().inSeconds < 30) {
        return;
      }
    }

    final updated = [
      StorySearchLogEntry(query: clean, timestamp: now),
      ...existing,
    ].take(maxSearchEntries).toList();

    try {
      await box.put(keySearchLog, updated.map((e) => e.toJson()).toList());
    } catch (_) {}
  }

  /// Returns all stored search activity log entries (newest first).
  static List<StorySearchLogEntry> getSearchLogs() {
    final box = _tryOpenBox();
    if (box == null) return const [];
    try {
      final raw = box.get(keySearchLog);
      if (raw is! List) return const [];
      final entries = <StorySearchLogEntry>[];
      for (final item in raw) {
        if (item is Map) {
          final parsed = StorySearchLogEntry.fromJson(item);
          if (parsed.query.isNotEmpty) entries.add(parsed);
        }
      }
      entries.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return entries;
    } catch (_) {
      return const [];
    }
  }

  /// Records a watch session snapshot with deduplication per media within 45 minutes
  /// so periodic playback auto-saves enrich (rather than spam) the session log.
  static Future<void> recordWatchSession({
    required int mediaId,
    required String mediaType,
    required String title,
    required int watchedMs,
    DateTime? timestamp,
  }) async {
    if (mediaId <= 0 || watchedMs < 30000) return;
    final box = _tryOpenBox();
    if (box == null) return;

    final now = timestamp ?? DateTime.now();
    final existing = getWatchSessions();

    final updated = List<StoryWatchSessionEntry>.from(existing);
    final recentIdx = updated.indexWhere(
      (s) =>
          s.mediaId == mediaId &&
          s.mediaType == mediaType &&
          now.difference(s.startedAt).abs().inMinutes <= 45,
    );

    if (recentIdx != -1) {
      final prev = updated[recentIdx];
      updated[recentIdx] = StoryWatchSessionEntry(
        mediaId: mediaId,
        mediaType: mediaType,
        title: title.isNotEmpty ? title : prev.title,
        watchedMs: watchedMs > prev.watchedMs ? watchedMs : prev.watchedMs,
        startedAt: prev.startedAt,
      );
    } else {
      updated.insert(
        0,
        StoryWatchSessionEntry(
          mediaId: mediaId,
          mediaType: mediaType,
          title: title,
          watchedMs: watchedMs,
          startedAt: now,
        ),
      );
    }

    final trimmed = updated.take(maxWatchSessions).toList();
    try {
      await box.put(keyWatchSessions, trimmed.map((e) => e.toJson()).toList());
    } catch (_) {}
  }

  /// Returns all stored watch session log entries (newest first).
  static List<StoryWatchSessionEntry> getWatchSessions() {
    final box = _tryOpenBox();
    if (box == null) return const [];
    try {
      final raw = box.get(keyWatchSessions);
      if (raw is! List) return const [];
      final entries = <StoryWatchSessionEntry>[];
      for (final item in raw) {
        if (item is Map) {
          final parsed = StoryWatchSessionEntry.fromJson(item);
          if (parsed.mediaId > 0) entries.add(parsed);
        }
      }
      entries.sort((a, b) => b.startedAt.compareTo(a.startedAt));
      return entries;
    } catch (_) {
      return const [];
    }
  }

  /// Merges imported search logs from a backup without duplicating identical entries.
  static Future<void> importSearchLogs(
    List<StorySearchLogEntry> incoming,
  ) async {
    if (incoming.isEmpty) return;
    final box = _tryOpenBox();
    if (box == null) return;

    final merged = <String, StorySearchLogEntry>{};
    for (final entry in [...getSearchLogs(), ...incoming]) {
      if (entry.query.trim().isEmpty) continue;
      final key =
          '${entry.query.toLowerCase()}_${entry.timestamp.toIso8601String()}';
      merged[key] = entry;
    }
    final list = merged.values.toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    final trimmed = list.take(maxSearchEntries).toList();
    try {
      await box.put(keySearchLog, trimmed.map((e) => e.toJson()).toList());
    } catch (_) {}
  }

  /// Merges imported watch sessions from a backup without duplicating identical entries.
  static Future<void> importWatchSessions(
    List<StoryWatchSessionEntry> incoming,
  ) async {
    if (incoming.isEmpty) return;
    final box = _tryOpenBox();
    if (box == null) return;

    final merged = <String, StoryWatchSessionEntry>{};
    for (final entry in [...getWatchSessions(), ...incoming]) {
      if (entry.mediaId <= 0) continue;
      final key =
          '${entry.mediaType}_${entry.mediaId}_${entry.startedAt.toIso8601String()}';
      final prev = merged[key];
      if (prev == null || entry.watchedMs > prev.watchedMs) {
        merged[key] = entry;
      }
    }
    final list = merged.values.toList()
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    final trimmed = list.take(maxWatchSessions).toList();
    try {
      await box.put(keyWatchSessions, trimmed.map((e) => e.toJson()).toList());
    } catch (_) {}
  }

  /// Marks a Home Story event banner as dismissed so it won't show again for [eventId].
  static Future<void> dismissEvent(String eventId) async {
    final clean = eventId.trim();
    if (clean.isEmpty) return;
    final box = _tryOpenBox();
    if (box == null) return;
    final current = getDismissedEventIds();
    if (current.contains(clean)) return;
    final updated = [clean, ...current].take(30).toList();
    try {
      await box.put(keyDismissedEvents, updated);
    } catch (_) {}
  }

  static Set<String> getDismissedEventIds() {
    final box = _tryOpenBox();
    if (box == null) return const {};
    try {
      final raw = box.get(keyDismissedEvents);
      if (raw is List) {
        return raw.map((e) => e.toString()).toSet();
      }
    } catch (_) {}
    return const {};
  }
}
