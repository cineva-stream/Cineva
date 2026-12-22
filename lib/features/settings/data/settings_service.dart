import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../../../../core/constants/app_constants.dart';
import 'legal_content.dart';

/// Centralized service for user preferences stored in Hive.
class SettingsService {
  static const String keyAppLanguage = 'app_language';
  static const String keyAppThemeMode = 'app_theme_mode';
  static const String keyDefaultSubtitleLang = 'default_subtitle_lang';
  static const String keyAutoTranslate = 'auto_translate_indonesian';
  static const String keyDefaultQuality = 'default_quality';
  static const String keySubtitleFontSize = 'subtitle_font_size';
  static const String keyWifiOnlySeeding = 'wifi_only_seeding';
  static const String keyAutoStopSeeding = 'auto_stop_seeding';
  static const String keyContentPreference = 'content_preference';
  static const String keyLastCloudSyncedAt = 'last_cloud_synced_at_ms';
  static const String keyLocalPreferencesUpdatedAt =
      'local_preferences_updated_at_ms';
  static const String keyHasSeenPlayerGestureTutorial =
      'has_seen_player_gesture_tutorial_v1';
  static const String keyReleaseRemindersEnabled =
      'watchlist_release_reminders_enabled';
  static const String keySkipIntroEnabled = 'skip_intro_enabled';

  static Box get _box => Hive.box(AppConstants.settingsBox);

  /// Records when local user preferences were last explicitly modified on this device.
  static Future<void> markLocalPreferencesUpdated([DateTime? timestamp]) async {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      final ms = (timestamp ?? DateTime.now()).millisecondsSinceEpoch;
      await _box.put(keyLocalPreferencesUpdatedAt, ms);
    } catch (_) {}
  }

  /// Returns the timestamp when local user preferences were last modified, or `null`.
  static DateTime? getLocalPreferencesUpdatedAt() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return null;
      final raw = _box.get(keyLocalPreferencesUpdatedAt);
      if (raw is int && raw > 0) {
        return DateTime.fromMillisecondsSinceEpoch(raw);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Persists the last successful Google Cloud Sync timestamp across app restarts
  /// so cold launches never mistake an old cloud snapshot for a newer remote update.
  static Future<void> setLastCloudSyncedAt(DateTime? timestamp) async {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      if (timestamp == null) {
        await _box.delete(keyLastCloudSyncedAt);
      } else {
        await _box.put(keyLastCloudSyncedAt, timestamp.millisecondsSinceEpoch);
      }
    } catch (_) {}
  }

  /// Loads the persisted last successful Google Cloud Sync timestamp, if any.
  static DateTime? getLastCloudSyncedAt() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return null;
      final raw = _box.get(keyLastCloudSyncedAt);
      if (raw is int && raw > 0) {
        return DateTime.fromMillisecondsSinceEpoch(raw);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// App interface language: 'id' (Bahasa Indonesia) or 'en' (English).
  /// Defaults to 'id'.
  static String getAppLanguage() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return 'id';
      return _box.get(keyAppLanguage, defaultValue: 'id') as String;
    } catch (_) {
      return 'id';
    }
  }

  static Future<void> setAppLanguage(String lang) async {
    await _box.put(keyAppLanguage, lang);
    await markLocalPreferencesUpdated();
  }

  /// App theme preference: 'dark' (default), 'light', or 'system'.
  static String getAppThemeMode() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return 'dark';
      return _box.get(keyAppThemeMode, defaultValue: 'dark') as String;
    } catch (_) {
      return 'dark';
    }
  }

  static Future<void> setAppThemeMode(String mode) async {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      await _box.put(keyAppThemeMode, mode);
      await markLocalPreferencesUpdated();
    } catch (_) {}
  }

  /// Whether the user has ticked "I understand" on the PlayerScreen gesture/keyboard
  /// live tutorial so it no longer auto-opens on every movie/TV playback.
  static bool hasSeenPlayerGestureTutorial() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return false;
      return _box.get(keyHasSeenPlayerGestureTutorial, defaultValue: false)
          as bool;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setHasSeenPlayerGestureTutorial(bool seen) async {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      await _box.put(keyHasSeenPlayerGestureTutorial, seen);
    } catch (_) {}
  }

  /// Content preference: 'all', 'indonesia', 'anime', 'hollywood', 'korea', 'japan', 'bollywood'.
  /// Defaults to 'all'.
  static String getContentPreference() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return 'all';
      return _box.get(keyContentPreference, defaultValue: 'all') as String;
    } catch (_) {
      return 'all';
    }
  }

  static Future<void> setContentPreference(String preference) async {
    await _box.put(keyContentPreference, preference);
    await markLocalPreferencesUpdated();
  }

  /// Default subtitle language: 'id' (Indonesia), 'en' (English), 'off' (Matikan).
  /// Defaults to 'id' (Indonesian).
  static String getDefaultSubtitleLang() {
    return _box.get(keyDefaultSubtitleLang, defaultValue: 'id') as String;
  }

  static Future<void> setDefaultSubtitleLang(String lang) async {
    await _box.put(keyDefaultSubtitleLang, lang);
    await markLocalPreferencesUpdated();
  }

  /// Whether to automatically translate English or available subtitles to Indonesian
  /// if native Indonesian subtitles are not available.
  /// Defaults to true.
  static bool getAutoTranslate() {
    return _box.get(keyAutoTranslate, defaultValue: true) as bool;
  }

  static Future<void> setAutoTranslate(bool enabled) async {
    await _box.put(keyAutoTranslate, enabled);
    await markLocalPreferencesUpdated();
  }

  /// Default streaming quality: 'Auto', '1080p', '720p', '480p'.
  /// Defaults to 'Auto'.
  static String getDefaultQuality() {
    return _box.get(keyDefaultQuality, defaultValue: 'Auto') as String;
  }

  static Future<void> setDefaultQuality(String quality) async {
    await _box.put(keyDefaultQuality, quality);
    await markLocalPreferencesUpdated();
  }

  /// Subtitle font size label: 'Kecil' (16), 'Sedang' (20), 'Besar' (24).
  static String getSubtitleFontSize() {
    return _box.get(keySubtitleFontSize, defaultValue: 'Sedang') as String;
  }

  static Future<void> setSubtitleFontSize(String size) async {
    await _box.put(keySubtitleFontSize, size);
  }

  /// Returns the subtitle font size in points/pixels based on user preference.
  /// 'Kecil' -> 16.0, 'Sedang' -> 20.0, 'Besar' -> 24.0.
  static double getSubtitleFontSizePoints() {
    try {
      final size = getSubtitleFontSize().toLowerCase();
      if (size.contains('kecil') || size.contains('small') || size == '16') {
        return 16.0;
      } else if (size.contains('besar') || size.contains('large') || size == '24') {
        return 24.0;
      } else {
        return 20.0;
      }
    } catch (_) {
      return 20.0;
    }
  }

  static bool getWifiOnlySeeding() {
    return _box.get(keyWifiOnlySeeding, defaultValue: true) as bool;
  }

  static Future<void> setWifiOnlySeeding(bool value) async {
    await _box.put(keyWifiOnlySeeding, value);
  }

  static const String keySubtitleBackground = 'subtitle_background';
  static const String keySubtitleStrokeWidth = 'subtitle_stroke_width';
  static const String keySubtitleBottomOffset = 'subtitle_bottom_offset';
  static const String keySubtitleTextColor = 'subtitle_text_color';
  static const String keyHardwareAcceleration = 'hardware_acceleration';
  static const String keyAutoPlayNextEpisode = 'auto_play_next_episode';
  static const String keyAlwaysOnDisplay = 'always_on_display';
  static const String keyDownloadLimit = 'download_limit';
  static const String keyUploadLimit = 'upload_limit';

  static String getSubtitleBackground() {
    return _box.get(keySubtitleBackground, defaultValue: 'Transparan') as String;
  }

  static Future<void> setSubtitleBackground(String bg) async {
    await _box.put(keySubtitleBackground, bg);
  }

  /// Returns the subtitle background opacity (0.0 to 1.0) based on user preference.
  /// 'Transparan' -> 0.0, 'Semi-Transparan' -> 0.5, 'Hitam Pekat' -> 1.0.
  static double getSubtitleBackgroundOpacity() {
    try {
      final bg = getSubtitleBackground().toLowerCase();
      if (bg.contains('semi')) {
        return 0.5;
      } else if (bg.contains('hitam') || bg.contains('pekat') || bg.contains('solid') || bg.contains('dark')) {
        return 1.0;
      } else {
        return 0.0;
      }
    } catch (_) {
      return 0.0;
    }
  }

  /// Subtitle stroke width (outline) in pixels. Default: 2.5
  static double getSubtitleStrokeWidth() {
    try {
      final val = _box.get(keySubtitleStrokeWidth);
      if (val is num) return val.toDouble();
      return 2.5;
    } catch (_) {
      return 2.5;
    }
  }

  static Future<void> setSubtitleStrokeWidth(double width) async {
    await _box.put(keySubtitleStrokeWidth, width);
  }

  /// Subtitle vertical position (bottom offset) in pixels. Default: 32.0
  static double getSubtitleBottomOffset() {
    try {
      final val = _box.get(keySubtitleBottomOffset);
      if (val is num) return val.toDouble();
      return 32.0;
    } catch (_) {
      return 32.0;
    }
  }

  static Future<void> setSubtitleBottomOffset(double offset) async {
    await _box.put(keySubtitleBottomOffset, offset);
  }

  /// Subtitle text color as ARGB integer. Default: 0xFFFFFFFF (White)
  static int getSubtitleTextColorValue() {
    try {
      final val = _box.get(keySubtitleTextColor);
      if (val is int) return val;
      return 0xFFFFFFFF;
    } catch (_) {
      return 0xFFFFFFFF;
    }
  }

  static Future<void> setSubtitleTextColorValue(int colorValue) async {
    await _box.put(keySubtitleTextColor, colorValue);
  }

  static bool getHardwareAcceleration() {
    return _box.get(keyHardwareAcceleration, defaultValue: true) as bool;
  }

  static Future<void> setHardwareAcceleration(bool enabled) async {
    await _box.put(keyHardwareAcceleration, enabled);
  }

  /// Whether to automatically play the next episode of a TV series after a 5s countdown.
  /// Defaults to true.
  static bool getAutoPlayNextEpisode() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return true;
      return _box.get(keyAutoPlayNextEpisode, defaultValue: true) as bool;
    } catch (_) {
      return true;
    }
  }

  static Future<void> setAutoPlayNextEpisode(bool enabled) async {
    await _box.put(keyAutoPlayNextEpisode, enabled);
  }

  /// Whether to keep the device display awake during active downloads on the
  /// Downloads screen and while inside any video player screen (playing or paused).
  /// Defaults to false.
  static bool getAlwaysOnDisplay() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return false;
      return _box.get(keyAlwaysOnDisplay, defaultValue: false) as bool;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setAlwaysOnDisplay(bool enabled) async {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      await _box.put(keyAlwaysOnDisplay, enabled);
      await markLocalPreferencesUpdated();
    } catch (_) {}
  }

  static String getDownloadLimit() {
    return _box.get(keyDownloadLimit, defaultValue: '10 MB/s') as String;
  }

  static Future<void> setDownloadLimit(String limit) async {
    await _box.put(keyDownloadLimit, limit);
  }

  static String getUploadLimit() {
    return _box.get(keyUploadLimit, defaultValue: '1 MB/s') as String;
  }

  static Future<void> setUploadLimit(String limit) async {
    await _box.put(keyUploadLimit, limit);
  }

  /// Clears user watch history.
  static Future<void> clearWatchHistory() async {
    final historyBox = Hive.box(AppConstants.historyBox);
    await historyBox.clear();
  }

  // ── Legal Terms & Privacy Acceptance ──
  static const String keyLegalAccepted = 'legal_terms_accepted';
  static const String keyLegalVersion = 'legal_terms_version';

  /// Versi dokumen legal yang terakhir disetujui pengguna (0 jika belum tercatat).
  /// Disimpan untuk keperluan audit; perubahan versi TIDAK memicu persetujuan ulang.
  static int acceptedLegalVersion() {
    return (_box.get(keyLegalVersion, defaultValue: 0) as num).toInt();
  }

  static bool hasAcceptedLegal() {
    return _box.get(keyLegalAccepted, defaultValue: false) as bool;
  }

  static Future<void> setLegalAccepted(bool accepted) async {
    await _box.put(keyLegalAccepted, accepted);
    if (accepted) {
      await _box.put(keyLegalVersion, LegalContentRepository.currentVersion);
    }
  }

  // ── Download Feature Announcement Modal ──
  static const String keyDownloadAnnouncementDismissed =
      'download_announcement_dismissed';
  static const String keyDownloadAnnouncementLastShown =
      'download_announcement_last_shown';

  static bool hasDismissedDownloadAnnouncement() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return false;
      return _box.get(keyDownloadAnnouncementDismissed, defaultValue: false)
          as bool;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setDismissedDownloadAnnouncement(bool dismissed) async {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      await _box.put(keyDownloadAnnouncementDismissed, dismissed);
    } catch (_) {}
  }

  static int? getDownloadAnnouncementLastShown() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return null;
      final val = _box.get(keyDownloadAnnouncementLastShown);
      if (val is int) return val;
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> setDownloadAnnouncementLastShown(int timestamp) async {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      await _box.put(keyDownloadAnnouncementLastShown, timestamp);
    } catch (_) {}
  }

  /// Determines whether the 12-hour throttled announcement modal should be shown.
  static bool shouldShowDownloadAnnouncement({DateTime? now, bool bypassTestCheck = false}) {
    if (!bypassTestCheck &&
        (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST'))) {
      return false;
    }
    if (hasDismissedDownloadAnnouncement()) return false;
    final lastShown = getDownloadAnnouncementLastShown();
    if (lastShown != null) {
      final currentTime = now ?? DateTime.now();
      final diff = currentTime
          .difference(DateTime.fromMillisecondsSinceEpoch(lastShown));
      if (diff.inHours < 12) return false;
    }
    return true;
  }

  static bool getReleaseRemindersEnabled() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return true;
      return _box.get(keyReleaseRemindersEnabled, defaultValue: true) as bool;
    } catch (_) {
      return true;
    }
  }

  static Future<void> setReleaseRemindersEnabled(bool enabled) async {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      await _box.put(keyReleaseRemindersEnabled, enabled);
      await markLocalPreferencesUpdated();
    } catch (_) {}
  }

  /// Whether Skip Intro button is enabled on Movies & TV Series (default OFF).
  static bool getSkipIntroEnabled() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return false;
      return _box.get(keySkipIntroEnabled, defaultValue: false) as bool;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setSkipIntroEnabled(bool enabled) async {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      await _box.put(keySkipIntroEnabled, enabled);
      await markLocalPreferencesUpdated();
    } catch (_) {}
  }

  /// Exports portable user preferences for cross-device synchronization.
  static Map<String, dynamic> exportPreferences() {
    return {
      keyAppLanguage: getAppLanguage(),
      keyAppThemeMode: getAppThemeMode(),
      keyContentPreference: getContentPreference(),
      keyDefaultSubtitleLang: getDefaultSubtitleLang(),
      keyAutoTranslate: getAutoTranslate(),
      keyDefaultQuality: getDefaultQuality(),
      keySubtitleFontSize: getSubtitleFontSize(),
      keySubtitleBackground: getSubtitleBackground(),
      keySubtitleStrokeWidth: getSubtitleStrokeWidth(),
      keySubtitleBottomOffset: getSubtitleBottomOffset(),
      keySubtitleTextColor: _box.get(keySubtitleTextColor),
      keyHardwareAcceleration: getHardwareAcceleration(),
      keyAutoPlayNextEpisode: getAutoPlayNextEpisode(),
      keySkipIntroEnabled: getSkipIntroEnabled(),
      keyWifiOnlySeeding: getWifiOnlySeeding(),
      keyReleaseRemindersEnabled: getReleaseRemindersEnabled(),
    };
  }

  /// Imports portable user preferences from a synchronized device.
  static Future<void> importPreferences(Map<String, dynamic> prefs) async {
    for (final entry in prefs.entries) {
      if (entry.key == keyLastCloudSyncedAt ||
          entry.key == keyLocalPreferencesUpdatedAt) {
        continue;
      }
      if (entry.value != null) {
        await _box.put(entry.key, entry.value);
      }
    }
  }

  // ── Legacy Package Migration Announcement Modal ──
  static const String keyLegacyMigrationDismissed =
      'legacy_migration_dismissed';

  static bool hasDismissedLegacyMigration() {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return false;
      return _box.get(keyLegacyMigrationDismissed, defaultValue: false) as bool;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setDismissedLegacyMigration(bool dismissed) async {
    try {
      if (!Hive.isBoxOpen(AppConstants.settingsBox)) return;
      await _box.put(keyLegacyMigrationDismissed, dismissed);
    } catch (_) {}
  }
}
