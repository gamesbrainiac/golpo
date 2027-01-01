import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/backup/backup_section.dart';
import 'package:golpo/features/settings/overview/settings_section_page.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:material_ui/material_ui.dart';

import '../support/device_fixtures.dart';
import '../support/settings_overview_harness.dart';
import '../support/settings_section.dart';

/// Usage: the listener scrolls down, opens Backup and goes back
Future<void> theListenerScrollsDownOpensBackupAndGoesBack(
  WidgetTester tester,
) async {
  useDevice(tester, phone);
  await openFullOverview(tester);
  await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
  await tester.pumpAndSettle();
  overviewPlace = tester.getTopLeft(settingsRow(SettingsSection.backup));
  await tester.tap(settingsRow(SettingsSection.backup));
  await tester.pumpAndSettle();
  expect(settingsPage(SettingsSection.backup), findsOneWidget);
  expect(find.byKey(backupExportKey), findsOneWidget);
  await tester.tap(find.byKey(settingsSectionBackKey));
  await tester.pumpAndSettle();
}
