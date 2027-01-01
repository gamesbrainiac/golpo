// Shared by the "No skip setting exists" scenario (task SRD-210): every text
// the plugin's settings and the app's settings show, read by scrolling the
// whole screen, and the words that would mean "skip or reduce the spend
// confirmation".
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/settings/overview/settings_section_page.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:material_ui/material_ui.dart';

import 'plugin_ui_harness.dart';

/// Every text of the screens the scenario opened.
final settingsTexts = <String>{};

/// The labels of every control (button, switch, checkbox, option) there: the
/// things a user could press to change how a spend is confirmed. Prose that
/// explains the confirmation is not an option.
final settingsControls = <String>{};

/// Words of an option that would skip or reduce the spend confirmation.
final skipWords = RegExp(
  r'skip|confirm|ask (?:me|every)|without asking|one.?tap|remember|'
  r'don.?t ask|auto.?(?:buy|spend|acquire|get)|spend|credit',
  caseSensitive: false,
);

Future<void> _collect(WidgetTester tester) async {
  try {
    await tester.pumpAndSettle();
    final scrollable = find.byType(Scrollable).first;
    await tester.fling(scrollable, const Offset(0, 5000), 5000);
    await tester.pumpAndSettle();
    for (var i = 0; i < 40; i++) {
      for (final e in find.byType(Text).evaluate()) {
        final text = (e.widget as Text).data;
        if (text != null) settingsTexts.add(text);
      }
      final controls = find.byWidgetPredicate(
        (w) =>
            w is ButtonStyleButton ||
            w is Switch ||
            w is Checkbox ||
            w is Radio ||
            w is ListTile ||
            w is SegmentedButton,
      );
      for (final control in controls.evaluate()) {
        find
            .descendant(
              of: find.byElementPredicate((e) => e == control),
              matching: find.byType(Text),
            )
            .evaluate()
            .map((e) => (e.widget as Text).data)
            .whereType<String>()
            .forEach(settingsControls.add);
      }
      await tester.drag(scrollable, const Offset(0, -300));
      await tester.pumpAndSettle();
    }
  } finally {}
}

/// Opens the plugin's settings, then the app's, and collects their texts.
Future<void> openAllSettings(WidgetTester tester, String plugin) async {
  settingsTexts.clear();
  settingsControls.clear();
  await ensurePluginScreen(tester, detailLocationOf(plugin));
  await _collect(tester);
  final context = tester.element(find.byType(Scaffold).first);
  final router = GoRouter.of(context)..go(AppRoutes.settings);
  await tester.pumpAndSettle();
  await _collect(tester);
  // The controls are on the pages of the sections. Those that were no part of
  // the Settings tab before have their own screens and tests.
  const ownScreens = {
    SettingsSection.playback,
    SettingsSection.aiSummaries,
    SettingsSection.unlinkedTexts,
    SettingsSection.plugins,
    SettingsSection.acquisitionHistory,
  };
  for (final section in SettingsSection.values) {
    if (ownScreens.contains(section)) continue;
    router.go(section.location);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsSectionPage), findsOneWidget);
    await _collect(tester);
  }
}
