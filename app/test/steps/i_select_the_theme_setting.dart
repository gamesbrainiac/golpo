import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:material_ui/material_ui.dart';

import '../support/shell_harness.dart';

/// Usage: I select the {'Dark'} theme setting
Future<void> iSelectTheThemeSetting(WidgetTester tester, String setting) async {
  if (find.byType(Scaffold).evaluate().isEmpty) {
    await pumpGolpoApp(tester, location: AppRoutes.settings);
  }
  await tester.tap(themeOption(setting));
  await tester.pumpAndSettle();
}
