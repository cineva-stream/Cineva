import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/backup/presentation/providers/backup_providers.dart';
import '../../features/settings/data/settings_service.dart';
import 'app_language.dart';
import 'app_strings.dart';

/// State notifier that manages the currently active application language.
class AppLanguageNotifier extends StateNotifier<AppLanguage> {
  final Ref? _ref;

  AppLanguageNotifier([AppLanguage? initialLanguage, this._ref])
      : super(initialLanguage ?? _loadInitialLanguage());

  static AppLanguage _loadInitialLanguage() {
    try {
      return AppLanguage.fromCode(SettingsService.getAppLanguage());
    } catch (_) {
      return AppLanguage.id;
    }
  }

  /// Reloads the active app language from Hive storage (e.g. after cloud/file restore).
  void refreshFromStorage() {
    final stored = _loadInitialLanguage();
    if (state != stored) {
      state = stored;
    }
  }

  /// Changes application language immediately and persists to Hive storage.
  Future<void> setLanguage(AppLanguage language) async {
    if (state == language) return;
    state = language;
    try {
      await SettingsService.setAppLanguage(language.code);
    } catch (_) {
      // Allow in-memory state change even if storage is unavailable (e.g. in tests)
    }
    try {
      _ref?.read(googleSyncProvider.notifier).scheduleAutoSync();
    } catch (_) {}
  }
}

/// Provider for current AppLanguage.
final appLanguageProvider = StateNotifierProvider<AppLanguageNotifier, AppLanguage>((ref) {
  return AppLanguageNotifier(null, ref);
});

/// Reactive provider for localized application strings.
final appStringsProvider = Provider<AppStrings>((ref) {
  final lang = ref.watch(appLanguageProvider);
  return AppStrings(lang);
});
