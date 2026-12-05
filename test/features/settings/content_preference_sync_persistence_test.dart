import 'dart:io';

import 'package:cineva/core/constants/app_constants.dart';
import 'package:cineva/core/constants/content_preference.dart';
import 'package:cineva/core/localization/app_language.dart';
import 'package:cineva/core/localization/app_language_provider.dart';
import 'package:cineva/features/backup/data/google_sync_service.dart';
import 'package:cineva/features/home/presentation/providers/home_providers.dart';
import 'package:cineva/features/settings/data/settings_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('cineva_pref_sync_test_');
    Hive.init(tempDir.path);
    await Hive.openBox(AppConstants.settingsBox);
  });

  setUp(() async {
    await Hive.box(AppConstants.settingsBox).clear();
  });

  tearDownAll(() async {
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('GoogleSyncService.resolveSyncDirection (Anti-Revert Protection)', () {
    test(
      'pushes local All (Global) instead of pulling stale Indonesia snapshot on cold restart',
      () {
        final day1CloudSync = DateTime(2026, 12, 4, 20, 0, 0);
        final day2LocalEditToAll = DateTime(2026, 12, 5, 9, 0, 0);

        // Even if lastCloudSyncedAt was null or equal to day1, localPrefsUpdatedAt
        // is newer than remoteExportedAt -> must PUSH, never revert to Indonesia.
        expect(
          GoogleSyncService.resolveSyncDirection(
            remoteExportedAt: day1CloudSync,
            lastCloudSyncedAt: day1CloudSync,
            localPreferencesUpdatedAt: day2LocalEditToAll,
          ),
          CloudSyncDirection.pushToCloud,
        );

        expect(
          GoogleSyncService.resolveSyncDirection(
            remoteExportedAt: day1CloudSync,
            lastCloudSyncedAt: null,
            localPreferencesUpdatedAt: day2LocalEditToAll,
          ),
          CloudSyncDirection.pushToCloud,
        );
      },
    );

    test('skips pull on cold restart when persisted lastCloudSyncedAt already matches remote', () {
      final syncedAt = DateTime(2026, 12, 5, 10, 0, 0);
      expect(
        GoogleSyncService.resolveSyncDirection(
          remoteExportedAt: syncedAt,
          lastCloudSyncedAt: syncedAt,
          localPreferencesUpdatedAt: DateTime(2026, 12, 5, 9, 55, 0),
        ),
        CloudSyncDirection.none,
      );
    });

    test('pulls from cloud when another device uploaded a genuinely newer snapshot', () {
      final deviceALastSync = DateTime(2026, 12, 5, 10, 0, 0);
      final deviceBRemoteUpdate = DateTime(2026, 12, 5, 14, 0, 0);

      expect(
        GoogleSyncService.resolveSyncDirection(
          remoteExportedAt: deviceBRemoteUpdate,
          lastCloudSyncedAt: deviceALastSync,
          localPreferencesUpdatedAt: DateTime(2026, 12, 5, 9, 0, 0),
        ),
        CloudSyncDirection.pullFromCloud,
      );
    });
  });

  group('SettingsService & Provider Persistence', () {
    test('persists All (Global) after Indonesia, tracks timestamps, and survives cold provider reload', () async {
      final container1 = ProviderContainer();
      addTearDown(container1.dispose);

      // Day 1: set to Indonesia and simulate cloud sync
      await container1
          .read(contentPreferenceProvider.notifier)
          .setPreference(ContentPreference.indonesia);
      final cloudTime = DateTime.now().subtract(const Duration(hours: 12));
      await SettingsService.setLastCloudSyncedAt(cloudTime);
      expect(SettingsService.getContentPreference(), 'indonesia');

      // Day 2: user switches back to All (Global)
      await container1
          .read(contentPreferenceProvider.notifier)
          .setPreference(ContentPreference.all);
      expect(container1.read(contentPreferenceProvider), ContentPreference.all);
      expect(SettingsService.getContentPreference(), 'all');

      final localUpdatedAt = SettingsService.getLocalPreferencesUpdatedAt();
      expect(localUpdatedAt, isNotNull);
      expect(localUpdatedAt!.isAfter(cloudTime), isTrue);

      // Simulate cold restart (fresh ProviderContainer)
      final container2 = ProviderContainer();
      addTearDown(container2.dispose);
      expect(container2.read(contentPreferenceProvider), ContentPreference.all);
      expect(SettingsService.getLastCloudSyncedAt(), isNotNull);

      // Conflict resolver must NOT pull the older Indonesia snapshot
      expect(
        GoogleSyncService.resolveSyncDirection(
          remoteExportedAt: cloudTime,
          lastCloudSyncedAt: SettingsService.getLastCloudSyncedAt(),
          localPreferencesUpdatedAt: SettingsService.getLocalPreferencesUpdatedAt(),
        ),
        CloudSyncDirection.pushToCloud,
      );
    });

    test('importPreferences ignores device sync metadata and refreshFromStorage updates providers', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final beforeSync = DateTime(2026, 12, 5, 12, 0, 0);
      await SettingsService.setLastCloudSyncedAt(beforeSync);

      await SettingsService.importPreferences({
        SettingsService.keyContentPreference: 'anime',
        SettingsService.keyAppLanguage: 'en',
        SettingsService.keyLastCloudSyncedAt: 1,
        SettingsService.keyLocalPreferencesUpdatedAt: 1,
      });

      // Device-local sync timestamps must not be clobbered by imported maps
      expect(SettingsService.getLastCloudSyncedAt(), beforeSync);

      container.read(contentPreferenceProvider.notifier).refreshFromStorage();
      container.read(appLanguageProvider.notifier).refreshFromStorage();

      expect(container.read(contentPreferenceProvider), ContentPreference.anime);
      expect(container.read(appLanguageProvider), AppLanguage.en);
    });
  });
}
