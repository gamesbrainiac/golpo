import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_filters.dart';
import 'package:material_ui/material_ui.dart';

import '../support/search_harness.dart';

/// Usage: the chip {'Mock Store'} shows a warning mark
Future<void> theChipShowsAWarningMark(
  WidgetTester tester,
  String param1,
) async {
  searchScenario.chipName = param1;
  expect(
    find.descendant(
      of: find.byKey(searchChipKey(chipSourceId(param1))),
      matching: find.byIcon(Icons.warning_amber),
    ),
    findsOneWidget,
  );
}
