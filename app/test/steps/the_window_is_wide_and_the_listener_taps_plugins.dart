import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';

import '../support/device_fixtures.dart';
import '../support/settings_overview_harness.dart';
import '../support/settings_section.dart';

/// Usage: the window is wide and the listener taps Plugins
Future<void> theWindowIsWideAndTheListenerTapsPlugins(
  WidgetTester tester,
) async {
  useDevice(tester, tablet, landscape: true);
  await openFullOverview(tester);
  expect(openSettingsRows(tester), [SettingsSection.appearance]);
  await tester.tap(settingsRow(SettingsSection.plugins));
  await tester.pumpAndSettle();
}
