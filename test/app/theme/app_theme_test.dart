import 'dart:async';

import 'package:cineva/app/theme/app_colors.dart';
import 'package:cineva/app/theme/app_theme.dart';
import 'package:cineva/app/theme/app_theme_provider.dart';
import 'package:cineva/app/theme/light_theme_warning_dialog.dart';
import 'package:cineva/core/localization/app_language.dart';
import 'package:cineva/core/localization/app_strings.dart';
import 'package:cineva/core/platform/edge_to_edge.dart';
import 'package:cineva/features/home/presentation/widgets/genre_selection_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  tearDown(() {
    AppColors.setBrightness(Brightness.dark);
  });

  group('AppThemePreference', () {
    test('parses dark, light, system and falls back to dark', () {
      expect(AppThemePreference.fromWire('dark'), AppThemePreference.dark);
      expect(AppThemePreference.fromWire('light'), AppThemePreference.light);
      expect(AppThemePreference.fromWire('system'), AppThemePreference.system);
      expect(AppThemePreference.fromWire('unknown'), AppThemePreference.dark);

      expect(AppThemePreference.dark.themeMode, ThemeMode.dark);
      expect(AppThemePreference.light.themeMode, ThemeMode.light);
      expect(AppThemePreference.system.themeMode, ThemeMode.system);
    });

    test('shouldShowLightDevWarning triggers when entering effective light mode', () {
      // Dark -> Light (always warn)
      expect(
        AppThemePreference.shouldShowLightDevWarning(
          previous: AppThemePreference.dark,
          next: AppThemePreference.light,
          platformBrightness: Brightness.dark,
        ),
        isTrue,
      );
      expect(
        AppThemePreference.shouldShowLightDevWarning(
          previous: AppThemePreference.dark,
          next: AppThemePreference.light,
          platformBrightness: Brightness.light,
        ),
        isTrue,
      );

      // Dark -> System when device is light (warn)
      expect(
        AppThemePreference.shouldShowLightDevWarning(
          previous: AppThemePreference.dark,
          next: AppThemePreference.system,
          platformBrightness: Brightness.light,
        ),
        isTrue,
      );

      // Dark -> System when device is dark (do not warn)
      expect(
        AppThemePreference.shouldShowLightDevWarning(
          previous: AppThemePreference.dark,
          next: AppThemePreference.system,
          platformBrightness: Brightness.dark,
        ),
        isFalse,
      );

      // Already light -> Light / System[light] (do not re-warn)
      expect(
        AppThemePreference.shouldShowLightDevWarning(
          previous: AppThemePreference.light,
          next: AppThemePreference.light,
          platformBrightness: Brightness.light,
        ),
        isFalse,
      );
      expect(
        AppThemePreference.shouldShowLightDevWarning(
          previous: AppThemePreference.system,
          next: AppThemePreference.light,
          platformBrightness: Brightness.light,
        ),
        isFalse,
      );

      // Light -> Dark (do not warn)
      expect(
        AppThemePreference.shouldShowLightDevWarning(
          previous: AppThemePreference.light,
          next: AppThemePreference.dark,
          platformBrightness: Brightness.light,
        ),
        isFalse,
      );
    });
  });

  group('LightThemeWarningDialog & 3-language strings', () {
    test('provides localized ID, EN, and HI warning strings mentioning Share Your Thoughts', () {
      final id = AppStrings(AppLanguage.id);
      final en = AppStrings(AppLanguage.en);
      final hi = AppStrings(AppLanguage.hi);

      expect(id.themeLightDevWarningTitle, isNotEmpty);
      expect(en.themeLightDevWarningTitle, isNotEmpty);
      expect(hi.themeLightDevWarningTitle, isNotEmpty);
      expect(id.themeLightDevWarningTitle, isNot(en.themeLightDevWarningTitle));
      expect(en.themeLightDevWarningTitle, isNot(hi.themeLightDevWarningTitle));

      expect(id.themeLightDevWarningMessage, contains('Kirim Masukan'));
      expect(en.themeLightDevWarningMessage, contains('Share Your Thoughts'));
      expect(hi.themeLightDevWarningMessage, contains('सुझाव भेजें'));

      expect(id.themeLightDevWarningOkBtn, isNot(en.themeLightDevWarningOkBtn));
      expect(en.themeLightDevWarningOkBtn, isNot(hi.themeLightDevWarningOkBtn));
    });

    testWidgets('renders warning dialog and invokes report callback', (tester) async {
      var reported = false;
      AppColors.setBrightness(Brightness.light);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => LightThemeWarningDialog.show(
                    ctx,
                    onReportTap: () => reported = true,
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('light_theme_dev_warning_dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('light_theme_warning_report_btn')));
      await tester.pumpAndSettle();

      expect(reported, isTrue);
      expect(find.byKey(const Key('light_theme_dev_warning_dialog')), findsNothing);
    });
  });

  group('AppColors & AppTheme Warm Alabaster Editorial', () {
    test('switches reactive tokens to Warm Alabaster in light mode while preserving Cinema Dark constants', () {
      AppColors.setBrightness(Brightness.light);
      expect(AppColors.isLight, isTrue);
      expect(AppColors.background, const Color(0xFFF6F5F2));
      expect(AppColors.surface, const Color(0xFFFFFFFF));
      expect(AppColors.textPrimary, const Color(0xFF141416));
      expect(AppColors.primary, const Color(0xFFF59E0B));

      // Fixed Cinema Dark tokens for video players must stay dark
      expect(AppColors.darkBackground, const Color(0xFF0C0C0D));
      expect(AppColors.darkSurface, const Color(0xFF18181B));
      expect(AppColors.darkTextPrimary, const Color(0xFFF2F0EC));

      AppColors.setBrightness(Brightness.dark);
      expect(AppColors.isLight, isFalse);
      expect(AppColors.background, const Color(0xFF0C0C0D));
      expect(AppColors.textPrimary, const Color(0xFFF2F0EC));
    });

    test('builds lightTheme, darkTheme, and matching edge-to-edge overlay styles', () async {
      ThemeData? light;
      ThemeData? dark;
      await runZonedGuarded(
        () async {
          light = AppTheme.lightTheme;
          dark = AppTheme.darkTheme;
          await Future<void>.delayed(Duration.zero);
        },
        (error, stack) {
          if (!error.toString().contains('allowRuntimeFetching')) {
            Error.throwWithStackTrace(error, stack);
          }
        },
      );

      expect(light!.brightness, Brightness.light);
      expect(light!.scaffoldBackgroundColor, const Color(0xFFF6F5F2));
      expect(dark!.brightness, Brightness.dark);
      expect(dark!.scaffoldBackgroundColor, const Color(0xFF0C0C0D));

      expect(
        CinevaEdgeToEdge.overlayStyleFor(Brightness.light).statusBarIconBrightness,
        Brightness.dark,
      );
      expect(
        CinevaEdgeToEdge.overlayStyleFor(Brightness.dark).statusBarIconBrightness,
        Brightness.light,
      );
    });

    test('heroOverlay uses light alabaster stops in light mode and dark stops in dark mode', () {
      AppColors.setBrightness(Brightness.light);
      expect(AppColors.heroOverlay.colors.last, const Color(0xFFF6F5F2));

      AppColors.setBrightness(Brightness.dark);
      expect(AppColors.heroOverlay.colors.last, const Color(0xFF0C0C0D));
    });

    testWidgets('GenreSelectionBottomSheet renders readable dark text in light mode', (tester) async {
      AppColors.setBrightness(Brightness.light);
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: GenreSelectionBottomSheet(),
            ),
          ),
        ),
      );
      await tester.pump();

      final actionText = tester.widget<Text>(find.text('Action'));
      expect(actionText.style?.color, AppColors.textPrimary);
      expect(actionText.style?.color, const Color(0xFF141416));
    });
  });
}
