import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:material_ui/material_ui.dart';

import '../support/settings_overview_harness.dart';
import '../support/settings_section.dart';

/// Usage: the overview stands where it was
Future<void> theOverviewStandsWhereItWas(WidgetTester tester) async {
  expect(
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels,
    greaterThan(0),
  );
  expect(tester.getTopLeft(settingsRow(SettingsSection.backup)), overviewPlace);
}
