import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';

import '../support/settings_section.dart';
import '../support/unsaved_input_harness.dart';

/// Usage: Golpo asks, and the Plugins page opens only after the listener chose to leave
Future<void> golpoAsksAndThePluginsPageOpensOnlyAfterTheListenerChoseToLeave(
  WidgetTester tester,
) async {
  final plugins = settingsPage(SettingsSection.plugins);
  await answerUnsaved(tester, leave: false);
  expect(plugins, findsNothing);
  expectTyped(tester, token: typedToken);
  await tester.tap(settingsRow(SettingsSection.plugins));
  await tester.pumpAndSettle();
  await answerUnsaved(tester, leave: true);
  expect(plugins, findsOneWidget);
  expect(openSettingsRows(tester), [SettingsSection.plugins]);
}
