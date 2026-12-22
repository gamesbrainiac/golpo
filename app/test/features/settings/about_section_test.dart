import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/theme/font_licenses.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/shell_harness.dart';

/// Scrolls Settings down to the About section (it is below the sections
/// above it, which the list builds lazily).
Future<void> _showAbout(WidgetTester tester) => tester.scrollUntilVisible(
  find.byKey(const ValueKey('licences-row')),
  200,
  scrollable: find.byType(Scrollable).first,
);

void main() {
  setUpAll(registerFontLicenses);

  testWidgets('the version row shows the version and build number', (
    tester,
  ) async {
    await pumpGolpoApp(tester, location: AppRoutes.settings);
    await _showAbout(tester);

    expect(find.text('1.2.3 (45)'), findsOneWidget);
  });

  testWidgets('the version row is announced with its version and build', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpGolpoApp(tester, location: AppRoutes.settings);
    await _showAbout(tester);

    expect(find.bySemanticsLabel('Version 1.2.3, build 45'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('an unreadable version shows Unknown', (tester) async {
    await pumpGolpoApp(
      tester,
      location: AppRoutes.settings,
      appInfo: AppInfo.unknown,
    );
    await _showAbout(tester);

    expect(find.text('Unknown'), findsOneWidget);
    expect(find.text('Unknown ()'), findsNothing);
  });

  testWidgets('loading the platform version falls back to Unknown', (
    tester,
  ) async {
    // No platform plugin answers in a test, so the read fails.
    final info = await tester.runAsync(loadAppInfo);

    expect(info?.version, 'Unknown');
    expect(info?.buildNumber, isEmpty);
  });

  testWidgets(
    'the licences row opens the licence page with the font licences',
    (tester) async {
      await pumpGolpoApp(tester, location: AppRoutes.settings);
      await _showAbout(tester);

      await tester.ensureVisible(find.byKey(const ValueKey('licences-row')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('licences-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('licences-row')));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Golpo'), findsWidgets);
      expect(find.text('Sora'), findsOneWidget);
    },
  );
}
