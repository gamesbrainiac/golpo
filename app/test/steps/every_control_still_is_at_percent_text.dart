import 'package:flutter_test/flutter_test.dart';

import '../support/player_text_layout_harness.dart';
import '../support/text_panel_checks.dart';

/// Usage: every control still is at {200} percent text
Future<void> everyControlStillIsAtPercentText(
  WidgetTester tester,
  num param1,
) async {
  await resizeWindow(tester, layoutScenario.size!, scale: param1 / 100);
  await expectControlsOnPanel(tester);
  expect(tester.takeException(), isNull);
}
