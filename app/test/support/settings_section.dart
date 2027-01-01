// The one way tests and journeys reach a control of Settings: over the
// overview, by the row of its section, to its page (settings-overview).
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_panes.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:material_ui/material_ui.dart';

/// The open page of [section], over the overview or beside it. The Downloads
/// tab has the same name, but no way back and no overview.
Finder settingsPage(SettingsSection section) => find.byElementPredicate((e) {
  final w = e.widget;
  return w is PlaceholderScreen &&
      w.title == section.title &&
      (w.leading != null || SettingsPanes.isBeside(e));
}, description: 'the page of ${section.title}');

/// The sections whose row is marked as the open one.
List<SettingsSection> openSettingsRows(WidgetTester tester) => [
  for (final section in SettingsSection.values)
    if (settingsRow(section).evaluate().isNotEmpty &&
        tester
                .widget<Semantics>(
                  find
                      .descendant(
                        of: settingsRow(section),
                        matching: find.byType(Semantics),
                      )
                      .first,
                )
                .properties
                .selected ==
            true)
      section,
];

/// The row of [section] in the overview.
Finder settingsRow(SettingsSection section) => find.byKey(section.rowKey);

/// Opens the overview of Settings as a listener does, unless it is open.
Future<void> openSettingsOverview(WidgetTester tester) async {
  final overview = settingsRow(SettingsSection.appearance);
  // Once for the tab, and once more when a page is open in it.
  for (var taps = 0; taps < 2 && overview.evaluate().isEmpty; taps++) {
    await tester.tap(find.byKey(navItemKey('Settings')));
    await tester.pumpAndSettle();
  }
  expect(overview, findsOneWidget, reason: 'the overview of Settings is open');
}

/// Opens the page of [section] over the overview, unless it is open.
Future<void> openSettingsSection(
  WidgetTester tester,
  SettingsSection section,
) async {
  if (settingsPage(section).evaluate().isNotEmpty) return;
  await openSettingsOverview(tester);
  final row = settingsRow(section);
  // In the middle, where nothing floats over it.
  await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
  await tester.pumpAndSettle();
  if (row.hitTestable().evaluate().isNotEmpty) {
    await tester.tap(row);
  } else {
    // At large text on a small screen the update banner covers the end of the
    // list: with the keyboard.
    final words = find.descendant(of: row, matching: find.text(section.title));
    Focus.of(tester.element(words)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  }
  await tester.pumpAndSettle();
  expect(settingsPage(section), findsOneWidget);
}
