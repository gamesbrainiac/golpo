import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:material_ui/material_ui.dart';

import '../support/settings_overview_harness.dart';
import '../support/settings_section.dart';

/// Usage: each section of the edition has one row with its name and an icon that no other row has
Future<void>
eachSectionOfTheEditionHasOneRowWithItsNameAndAnIconThatNoOtherRowHas(
  WidgetTester tester,
) async {
  expect(settingsRowsShown(), SettingsSection.values);
  final icons = <IconData?>{};
  for (final section in SettingsSection.values) {
    Finder inRow(Finder what) =>
        find.descendant(of: settingsRow(section), matching: what);
    expect(inRow(find.text(section.title)), findsOneWidget);
    final icon = tester.widget<Icon>(inRow(find.byType(Icon)).first).icon;
    expect(icon, isNot(Icons.chevron_right), reason: section.title);
    expect(icons.add(icon), isTrue, reason: '${section.title} has its own');
  }
  // No explanations and no controls.
  expect(find.byType(Switch), findsNothing);
}
