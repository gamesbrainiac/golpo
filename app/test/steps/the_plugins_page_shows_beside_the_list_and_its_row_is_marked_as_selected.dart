import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/settings_screen.dart';

import '../support/settings_section.dart';

/// Usage: the Plugins page shows beside the list and its row is marked as selected
Future<void> thePluginsPageShowsBesideTheListAndItsRowIsMarkedAsSelected(
  WidgetTester tester,
) async {
  final page = settingsPage(SettingsSection.plugins);
  final list = find.byType(SettingsScreen);
  expect(page, findsOneWidget);
  expect(tester.getRect(list).right, tester.getRect(page).left);
  expect(openSettingsRows(tester), [SettingsSection.plugins]);
}
