import 'package:flutter_test/flutter_test.dart';

import '../support/player_text_layout_harness.dart';
import '../support/text_panel_checks.dart';

/// Usage: its last line ends above the panel
Future<void> itsLastLineEndsAboveThePanel(WidgetTester tester) async {
  expect(
    paragraphRect(tester, 'C3P29S1').bottom,
    lessThan(panelRect(tester).top),
  );
}
