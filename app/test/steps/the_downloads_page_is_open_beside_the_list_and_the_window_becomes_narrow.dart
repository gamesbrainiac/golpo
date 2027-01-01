import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/settings_screen.dart';

import '../support/device_fixtures.dart';
import '../support/settings_overview_harness.dart';
import '../support/settings_section.dart';

/// Usage: the Downloads page is open beside the list and the window becomes narrow
Future<void> theDownloadsPageIsOpenBesideTheListAndTheWindowBecomesNarrow(
  WidgetTester tester,
) async {
  useDevice(tester, tablet, landscape: true);
  await openFullOverview(tester);
  await openSettingsSection(tester, SettingsSection.downloads);
  expect(find.byType(SettingsScreen), findsOneWidget);
  await rotateDevice(tester, landscape: false);
}
