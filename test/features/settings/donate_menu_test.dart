import 'dart:io';

import 'package:cineva/app/theme/app_colors.dart';
import 'package:cineva/app/theme/app_theme.dart';
import 'package:cineva/core/constants/app_constants.dart';
import 'package:cineva/core/localization/app_language.dart';
import 'package:cineva/core/localization/app_language_provider.dart';
import 'package:cineva/core/localization/app_strings.dart';
import 'package:cineva/features/settings/presentation/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

class _TestLangNotifier extends AppLanguageNotifier {
  _TestLangNotifier(super.initialLanguage);

  @override
  Future<void> setLanguage(AppLanguage language) async {
    state = language;
  }
}

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    hiveDir = await Directory.systemTemp.createTemp('cineva_donate_test_');
    Hive.init(hiveDir.path);
    await Hive.openBox(AppConstants.settingsBox);
    await Hive.openBox(AppConstants.downloadsBox);
    await Hive.openBox(AppConstants.historyBox);
    await Hive.openBox(AppConstants.watchlistBox);
  });

  tearDownAll(() async {
    SettingsScreen.debugUrlLauncherOverride = null;
    await Hive.close();
    try {
      if (await hiveDir.exists()) {
        await hiveDir.delete(recursive: true);
      }
    } catch (_) {}
  });

  tearDown(() {
    SettingsScreen.debugUrlLauncherOverride = null;
    AppColors.setBrightness(Brightness.dark);
  });

  test('AppStrings provides localized Donasi strings for id, en, and hi', () {
    for (final lang in AppLanguage.values) {
      final s = AppStrings(lang);
      expect(s.settingsDonateTitle.trim(), isNotEmpty);
      expect(s.settingsDonateSubtitle.trim(), isNotEmpty);
      expect(s.settingsDonateSheetTitle.trim(), isNotEmpty);
      expect(s.settingsDonateSheetDesc.trim(), isNotEmpty);
      expect(s.settingsDonateExternalNotice.trim(), isNotEmpty);
      expect(s.settingsDonateOpenBrowserBtn.trim(), isNotEmpty);
    }
    expect(const AppStrings(AppLanguage.id).settingsDonateTitle, 'Donasi');
    expect(const AppStrings(AppLanguage.en).settingsDonateTitle, 'Donate');
  });

  testWidgets(
    'Tapping Donasi opens trust confirmation bottom sheet before launching browser',
    (tester) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final launchedUris = <Uri>[];
      SettingsScreen.debugUrlLauncherOverride = (uri) async {
        launchedUris.add(uri);
        return true;
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appLanguageProvider.overrideWith(
              (ref) => _TestLangNotifier(AppLanguage.id),
            ),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final donateTile = find.byKey(const Key('settings_donate_tile'));
      await tester.scrollUntilVisible(donateTile, 300);
      await tester.pumpAndSettle();

      expect(donateTile, findsOneWidget);
      expect(find.text('Donasi'), findsOneWidget);

      // 1. Tap Donasi menu -> must show bottom sheet, NOT launch browser yet
      await tester.tap(donateTile);
      await tester.pumpAndSettle();

      expect(launchedUris, isEmpty);
      expect(find.text('Dukung Pengembangan Cineva'), findsOneWidget);
      expect(find.text(SettingsScreen.donationUrl), findsOneWidget);
      expect(
        find.byKey(const Key('donate_open_browser_button')),
        findsOneWidget,
      );

      // 2. Tap Batal -> closes sheet without launching browser
      await tester.tap(find.byKey(const Key('donate_cancel_button')));
      await tester.pumpAndSettle();

      expect(launchedUris, isEmpty);
      expect(find.text('Dukung Pengembangan Cineva'), findsNothing);

      // 3. Re-open and tap Buka di Browser -> launches exact SociaBuzz link
      await tester.tap(donateTile);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('donate_open_browser_button')));
      await tester.pumpAndSettle();

      expect(launchedUris, [Uri.parse('https://sociabuzz.com/cinevagroup/donate')]);
      expect(find.text('Dukung Pengembangan Cineva'), findsNothing);
    },
  );

  testWidgets(
    'Donasi bottom sheet uses high-contrast Light Theme colors when brightness is light',
    (tester) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      AppColors.setBrightness(Brightness.light);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appLanguageProvider.overrideWith(
              (ref) => _TestLangNotifier(AppLanguage.id),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final donateTile = find.byKey(const Key('settings_donate_tile'));
      await tester.scrollUntilVisible(donateTile, 300);
      await tester.pumpAndSettle();

      await tester.tap(donateTile);
      await tester.pumpAndSettle();

      // Sheet title & notice use dark charcoal and deep amber for contrast on white
      final titleWidget = tester.widget<Text>(
        find.text('Dukung Pengembangan Cineva'),
      );
      expect(titleWidget.style?.color, const Color(0xFF141416));

      final noticeWidget = tester.widget<Text>(
        find.text('Tautan eksternal terverifikasi • Dibuka di browser'),
      );
      expect(noticeWidget.style?.color, AppColors.primaryDark);

      // Primary button uses dark ink (#141416) on amber (#F59E0B) so it stays sharp in light mode
      final openBtn = tester.widget<ElevatedButton>(
        find.byKey(const Key('donate_open_browser_button')),
      );
      expect(
        openBtn.style?.backgroundColor?.resolve(<WidgetState>{}),
        AppColors.primary,
      );
      expect(
        openBtn.style?.foregroundColor?.resolve(<WidgetState>{}),
        const Color(0xFF141416),
      );

      // Cancel button uses primary dark ink in light mode
      final cancelBtn = tester.widget<OutlinedButton>(
        find.byKey(const Key('donate_cancel_button')),
      );
      expect(
        cancelBtn.style?.foregroundColor?.resolve(<WidgetState>{}),
        const Color(0xFF141416),
      );
    },
  );
}
