import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_a11y_harness.dart';
import '../support/downloads_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: a screen reader focuses the active row
///
/// Opens the tab and focuses the info node of the title the scenario is about.
Future<void> aScreenReaderFocusesTheActiveRow(WidgetTester tester) async {
  await screenReaderOnDownloads(tester);
  playerScenario.focusedNode = rowInfoNode(
    tester,
    downloadsScenario.titleOnScreen!,
  );
}
