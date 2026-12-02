import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cineva/app/theme/app_colors.dart';
import 'package:cineva/app/theme/app_theme.dart';
import 'package:cineva/core/platform/edge_to_edge.dart';

void main() {
  group('CinevaEdgeToEdge specification tests', () {
    test('overlayStyle uses transparent system bars, light icons, and no forced contrast', () {
      const style = CinevaEdgeToEdge.overlayStyle;
      expect(style.statusBarColor, Colors.transparent);
      expect(style.systemNavigationBarColor, Colors.transparent);
      expect(style.systemNavigationBarDividerColor, Colors.transparent);
      expect(style.statusBarIconBrightness, Brightness.light);
      expect(style.systemNavigationBarIconBrightness, Brightness.light);
      expect(style.systemNavigationBarContrastEnforced, isFalse);
    });

    testWidgets('AppTheme AppBarTheme inherits CinevaEdgeToEdge.overlayStyle', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.theme?.appBarTheme.systemOverlayStyle, CinevaEdgeToEdge.overlayStyle);
      expect(app.theme?.scaffoldBackgroundColor, AppColors.background);
    });

    testWidgets('scrollBottomPadding and shellScrollBottomPadding account for system bars cleanly', (tester) async {
      late double standaloneBottom;
      late double mobileShellBottom;
      late double wideShellBottom;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            padding: EdgeInsets.only(top: 32, bottom: 24),
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Builder(
              builder: (context) {
                standaloneBottom = CinevaEdgeToEdge.scrollBottomPadding(context);
                mobileShellBottom = CinevaEdgeToEdge.shellScrollBottomPadding(
                  context,
                  hasBottomNav: true,
                );
                wideShellBottom = CinevaEdgeToEdge.shellScrollBottomPadding(
                  context,
                  hasBottomNav: false,
                );
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(standaloneBottom, 48.0); // 24 + 24
      expect(mobileShellBottom, 24.0); // MainShell docked bar already occupies bottom inset
      expect(wideShellBottom, 48.0); // 24 + 24
    });

    testWidgets('imeBottomPadding avoids double padding when keyboard is open', (tester) async {
      late double closedImeBottom;
      late double openImeBottom;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            padding: EdgeInsets.only(bottom: 24),
            viewInsets: EdgeInsets.zero,
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Builder(
              builder: (context) {
                closedImeBottom = CinevaEdgeToEdge.imeBottomPadding(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            padding: EdgeInsets.only(bottom: 24),
            viewInsets: EdgeInsets.only(bottom: 300),
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Builder(
              builder: (context) {
                openImeBottom = CinevaEdgeToEdge.imeBottomPadding(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(closedImeBottom, 40.0); // max(0, 24) + 16
      expect(openImeBottom, 316.0); // max(300, 24) + 16 (no 300+24 double padding!)
    });

    testWidgets('StatusBarProtection renders translucent scrim only when top inset > 0', (tester) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(padding: EdgeInsets.zero),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Stack(children: [StatusBarProtection()]),
          ),
        ),
      );
      expect(find.byType(DecoratedBox), findsNothing);

      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(padding: EdgeInsets.only(top: 40)),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Stack(children: [StatusBarProtection()]),
          ),
        ),
      );
      expect(find.byType(DecoratedBox), findsOneWidget);
      final positioned = tester.widget<Positioned>(find.byType(Positioned));
      expect(positioned.height, closeTo(48.0, 0.01));
    });
  });
}
