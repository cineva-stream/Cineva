import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/app_strings.dart';
import '../../features/settings/data/settings_service.dart';

enum AppThemePreference {
  dark,
  light,
  system;

  static AppThemePreference fromWire(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'light':
        return AppThemePreference.light;
      case 'system':
        return AppThemePreference.system;
      default:
        return AppThemePreference.dark;
    }
  }

  String get wireKey => name;

  ThemeMode get themeMode {
    switch (this) {
      case AppThemePreference.light:
        return ThemeMode.light;
      case AppThemePreference.system:
        return ThemeMode.system;
      case AppThemePreference.dark:
        return ThemeMode.dark;
    }
  }

  String localizedLabel(AppStrings s) {
    switch (this) {
      case AppThemePreference.light:
        return s.themeLight;
      case AppThemePreference.system:
        return s.themeSystem;
      case AppThemePreference.dark:
        return s.themeDark;
    }
  }

  static bool isEffectiveLight(
    AppThemePreference preference,
    Brightness platformBrightness,
  ) {
    switch (preference) {
      case AppThemePreference.light:
        return true;
      case AppThemePreference.dark:
        return false;
      case AppThemePreference.system:
        return platformBrightness == Brightness.light;
    }
  }

  /// Returns true when switching from [previous] to [next] transitions
  /// the app into effective light mode (explicit Light, or System Default
  /// while the device is currently in light mode).
  static bool shouldShowLightDevWarning({
    required AppThemePreference previous,
    required AppThemePreference next,
    required Brightness platformBrightness,
  }) {
    return !isEffectiveLight(previous, platformBrightness) &&
        isEffectiveLight(next, platformBrightness);
  }

  IconData get icon {
    switch (this) {
      case AppThemePreference.light:
        return Icons.light_mode_rounded;
      case AppThemePreference.system:
        return Icons.brightness_auto_rounded;
      case AppThemePreference.dark:
        return Icons.dark_mode_rounded;
    }
  }
}

class AppThemePreferenceNotifier extends StateNotifier<AppThemePreference> {
  AppThemePreferenceNotifier()
      : super(AppThemePreference.fromWire(SettingsService.getAppThemeMode()));

  Future<void> setPreference(AppThemePreference preference) async {
    state = preference;
    await SettingsService.setAppThemeMode(preference.wireKey);
  }

  void refreshFromStorage() {
    state = AppThemePreference.fromWire(SettingsService.getAppThemeMode());
  }
}

final appThemePreferenceProvider =
    StateNotifierProvider<AppThemePreferenceNotifier, AppThemePreference>(
  (ref) => AppThemePreferenceNotifier(),
);

/// One-shot signal read by [CinevaApp] so the light theme development warning
/// popup survives the `KeyedSubtree` theme rebuild cleanly.
final pendingLightThemeWarningProvider = StateProvider<bool>((ref) => false);
