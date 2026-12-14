import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:cineva/core/constants/app_constants.dart';
import 'package:cineva/core/localization/app_language.dart';
import 'package:cineva/core/localization/app_language_provider.dart';
import 'package:cineva/core/localization/app_strings.dart';
import 'package:cineva/core/platform/screen_wakelock_service.dart';
import 'package:cineva/features/download/data/repositories/download_repository.dart';
import 'package:cineva/features/download/domain/models/download_item.dart';
import 'package:cineva/features/download/presentation/providers/download_provider.dart';
import 'package:cineva/features/download/presentation/screens/download_list_screen.dart';
import 'package:cineva/features/settings/data/settings_service.dart';
import 'package:cineva/features/settings/presentation/screens/settings_screen.dart';

class _TestLangNotifier extends AppLanguageNotifier {
  _TestLangNotifier(super.initialLanguage);

  @override
  Future<void> setLanguage(AppLanguage language) async {
    state = language;
  }
}

class _TestDownloadNotifier extends DownloadNotifier {
  _TestDownloadNotifier(super.repo, List<DownloadItem> items) {
    state = items;
  }

  void setItems(List<DownloadItem> items) {
    state = items;
  }
}

DownloadItem _makeDownload({
  required String id,
  required DownloadStatus status,
}) {
  return DownloadItem(
    id: id,
    tmdbId: 550,
    title: 'Fight Club',
    mediaType: 'movie',
    releaseYear: '1999',
    resolution: '1080p',
    estimatedSizeBytes: 1000000000,
    downloadedBytes: 250000000,
    totalBytes: 1000000000,
    status: status,
    progress: status == DownloadStatus.completed ? 1.0 : 0.25,
    speed: status == DownloadStatus.downloading ? '5.2 MB/s' : 'Dijeda',
    videoFileName: 'Fight Club - 1999.mp4',
    subtitleFileName: 'Fight Club - 1999.srt',
    videoPath: '/tmp/fight_club/master.m3u8',
    createdAt: DateTime(2026, 1, 1),
  );
}

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    hiveDir = await Directory.systemTemp.createTemp('cineva_aod_test_');
    Hive.init(hiveDir.path);
    await Hive.openBox(AppConstants.settingsBox);
    await Hive.openBox(AppConstants.downloadsBox);
    await Hive.openBox(AppConstants.historyBox);
    await Hive.openBox(AppConstants.watchlistBox);
  });

  tearDownAll(() async {
    ScreenWakeLockService.resetForTest();
    await Hive.close();
    try {
      if (await hiveDir.exists()) {
        await hiveDir.delete(recursive: true);
      }
    } catch (_) {}
  });

  group('Always On Display Settings & ScreenWakeLockService Unit Tests', () {
    setUp(() async {
      ScreenWakeLockService.resetForTest();
      await Hive.box(AppConstants.settingsBox).clear();
    });

    test('Defaults to OFF (false) and persists ON/OFF cleanly in Hive', () async {
      expect(SettingsService.getAlwaysOnDisplay(), isFalse);

      await SettingsService.setAlwaysOnDisplay(true);
      expect(SettingsService.getAlwaysOnDisplay(), isTrue);

      await SettingsService.setAlwaysOnDisplay(false);
      expect(SettingsService.getAlwaysOnDisplay(), isFalse);
    });

    test('AppStrings provides localized 3-language labels for Always On Display', () {
      for (final lang in AppLanguage.values) {
        final s = AppStrings(lang);
        expect(s.settingsAlwaysOnDisplay, equals('Always On Display'));
        expect(s.settingsAlwaysOnDisplayDesc.trim(), isNotEmpty);
      }
    });

    test('ScreenWakeLockService enforces setting guard and reference-counted holders', () async {
      final events = <bool>[];
      ScreenWakeLockService.debugOnWakeLockChanged = events.add;

      // 1. Default setting is OFF -> acquiring holders must NOT enable wake lock
      await ScreenWakeLockService.acquire(ScreenWakeLockService.holderPlayer);
      expect(ScreenWakeLockService.isWakeLockEnabled, isFalse);
      expect(events, equals([false]));

      // 2. Turn setting ON while player holder is active -> immediately enables wake lock
      await SettingsService.setAlwaysOnDisplay(true);
      await ScreenWakeLockService.syncWithSetting();
      expect(ScreenWakeLockService.isWakeLockEnabled, isTrue);
      expect(events, equals([false, true]));

      // 3. Overlapping download holder + releasing player keeps wake lock ON
      await ScreenWakeLockService.acquire(ScreenWakeLockService.holderDownloadScreen);
      await ScreenWakeLockService.release(ScreenWakeLockService.holderPlayer);
      expect(ScreenWakeLockService.isWakeLockEnabled, isTrue);
      expect(events, equals([false, true])); // no redundant toggle

      // 4. Releasing last holder disables wake lock
      await ScreenWakeLockService.release(ScreenWakeLockService.holderDownloadScreen);
      expect(ScreenWakeLockService.isWakeLockEnabled, isFalse);
      expect(events, equals([false, true, false]));

      // 5. Acquiring YouTube/LiveTV holders works and turning setting OFF disables immediately
      await ScreenWakeLockService.acquire(ScreenWakeLockService.holderYouTubePlayer);
      expect(ScreenWakeLockService.isWakeLockEnabled, isTrue);
      await SettingsService.setAlwaysOnDisplay(false);
      await ScreenWakeLockService.syncWithSetting();
      expect(ScreenWakeLockService.isWakeLockEnabled, isFalse);
    });
  });

  group('Always On Display SettingsScreen Widget Test', () {
    setUpAll(() async {
      ScreenWakeLockService.resetForTest();
      await Hive.box(AppConstants.settingsBox).clear();
    });

    testWidgets('SettingsScreen displays Always On Display toggle with default OFF state', (tester) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appLanguageProvider.overrideWith((ref) => _TestLangNotifier(AppLanguage.id)),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final toggleFinder = find.byKey(const Key('settings_always_on_display_toggle'));
      await tester.scrollUntilVisible(toggleFinder, 300);
      await tester.pump();

      expect(toggleFinder, findsOneWidget);
      expect(find.text('Always On Display'), findsOneWidget);
      final switchFinder = find.descendant(
        of: toggleFinder,
        matching: find.byType(Switch),
      );
      expect(tester.widget<Switch>(switchFinder).value, isFalse);
      expect(SettingsService.getAlwaysOnDisplay(), isFalse);
    });
  });

  group('Always On Display DownloadListScreen Widget Test', () {
    setUpAll(() async {
      ScreenWakeLockService.resetForTest();
      await SettingsService.setAlwaysOnDisplay(true);
    });

    testWidgets('DownloadListScreen acquires wake lock only during active download and releases on pause/dispose', (tester) async {
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final events = <bool>[];
      ScreenWakeLockService.debugOnWakeLockChanged = events.add;

      late _TestDownloadNotifier notifier;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appLanguageProvider.overrideWith((ref) => _TestLangNotifier(AppLanguage.id)),
            downloadManagerProvider.overrideWith((ref) {
              notifier = _TestDownloadNotifier(
                ref.watch(downloadRepositoryProvider),
                [_makeDownload(id: 'movie_550', status: DownloadStatus.downloading)],
              );
              return notifier;
            }),
          ],
          child: const MaterialApp(home: DownloadListScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Active download on DownloadListScreen -> wake lock ON
      expect(
        ScreenWakeLockService.activeHolders,
        contains(ScreenWakeLockService.holderDownloadScreen),
      );
      expect(ScreenWakeLockService.isWakeLockEnabled, isTrue);

      // Pause download -> wake lock automatically turns OFF
      notifier.setItems([
        _makeDownload(id: 'movie_550', status: DownloadStatus.paused),
      ]);
      await tester.pump();
      expect(ScreenWakeLockService.isWakeLockEnabled, isFalse);

      // Finalizing download -> wake lock turns ON again
      notifier.setItems([
        _makeDownload(id: 'movie_550', status: DownloadStatus.finalizing),
      ]);
      await tester.pump();
      expect(ScreenWakeLockService.isWakeLockEnabled, isTrue);

      // Leaving DownloadListScreen (dispose) -> releases wake lock even while downloading
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pump();
      expect(ScreenWakeLockService.isWakeLockEnabled, isFalse);
      expect(
        ScreenWakeLockService.activeHolders,
        isNot(contains(ScreenWakeLockService.holderDownloadScreen)),
      );
      expect(events, equals([true, false, true, false]));
    });
  });
}
