import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../features/settings/data/settings_service.dart';

/// Centralized, reference-counted keep-screen-on manager for Cineva's
/// **Always On Display** setting.
///
/// Multiple screens (e.g. `player_screen`, `youtube_player`, `live_tv_player`,
/// `download_screen`) can independently [acquire] and [release] a display wake
/// hold without clobbering each other. The native display flag
/// (`FLAG_KEEP_SCREEN_ON` on Android / `SetThreadExecutionState` on Windows) is
/// enabled if and only if:
///   `SettingsService.getAlwaysOnDisplay() == true && _activeHolders.isNotEmpty`.
class ScreenWakeLockService {
  ScreenWakeLockService._();

  static const MethodChannel _channel = MethodChannel(
    'com.cinevagroup.cinevastream/wakelock',
  );

  static const String holderPlayer = 'player_screen';
  static const String holderYouTubePlayer = 'youtube_player';
  static const String holderLiveTvPlayer = 'live_tv_player';
  static const String holderLivePlayer = 'live_player';
  static const String holderDownloadScreen = 'download_screen';

  static final Set<String> _activeHolders = <String>{};
  static bool? _lastAppliedState;

  /// Optional test hook invoked whenever the effective wake-lock state changes.
  @visibleForTesting
  static void Function(bool enabled)? debugOnWakeLockChanged;

  /// Current active holder tags (unmodifiable snapshot for diagnostics & tests).
  static Set<String> get activeHolders => Set<String>.unmodifiable(_activeHolders);

  /// Whether the display is currently requested to stay awake.
  static bool get isWakeLockEnabled =>
      SettingsService.getAlwaysOnDisplay() && _activeHolders.isNotEmpty;

  /// Marks [holderTag] as actively requesting Always On Display.
  static Future<void> acquire(String holderTag) async {
    _activeHolders.add(holderTag);
    await syncWithSetting();
  }

  /// Releases [holderTag]'s Always On Display request.
  static Future<void> release(String holderTag) async {
    _activeHolders.remove(holderTag);
    await syncWithSetting();
  }

  /// Convenience toggle for screens whose keep-awake condition is dynamic
  /// (e.g. `DownloadListScreen` when active downloads start or finish).
  static Future<void> setHolderActive(String holderTag, bool active) async {
    if (active) {
      await acquire(holderTag);
    } else {
      await release(holderTag);
    }
  }

  /// Re-evaluates the effective wake-lock state against
  /// [SettingsService.getAlwaysOnDisplay] and updates the native window flag
  /// only when the effective boolean changes.
  static Future<void> syncWithSetting() async {
    final shouldEnable =
        SettingsService.getAlwaysOnDisplay() && _activeHolders.isNotEmpty;
    if (_lastAppliedState == shouldEnable) return;
    _lastAppliedState = shouldEnable;

    debugOnWakeLockChanged?.call(shouldEnable);

    if (kIsWeb) return;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (!Platform.isAndroid && !Platform.isWindows) return;

    try {
      await _channel.invokeMethod<bool>('setKeepScreenOn', {
        'enabled': shouldEnable,
      });
    } catch (e) {
      debugPrint('[ScreenWakeLockService] setKeepScreenOn($shouldEnable) note: $e');
    }
  }

  /// Resets internal holder tracking for unit/widget tests.
  @visibleForTesting
  static void resetForTest() {
    _activeHolders.clear();
    _lastAppliedState = null;
    debugOnWakeLockChanged = null;
  }
}
