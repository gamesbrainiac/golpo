import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';

import '../support/settings_overview_harness.dart';
import '../support/settings_section.dart';

/// Usage: every name and state line is readable in full and every row opens its page
Future<void> everyNameAndStateLineIsReadableInFullAndEveryRowOpensItsPage(
  WidgetTester tester,
) async {
  expect(settingsRowsShown(), SettingsSection.values);
  expectOverviewReadable(tester);
  for (final section in SettingsSection.values) {
    expect(settingsStateLine(tester, section), isNotNull);
    await openSettingsSection(tester, section);
    expect(tester.takeException(), isNull, reason: section.title);
    await openSettingsOverview(tester);
  }
}
