import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_a11y_harness.dart';
import '../support/downloads_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: a screen reader focuses the fix action
///
/// The first control of the entry on screen (the fix comes first).
Future<void> aScreenReaderFocusesTheFixAction(WidgetTester tester) async {
  await screenReaderOnDownloads(tester);
  playerScenario.focusedNode = controlNodesOf(
    tester,
    downloadsScenario.controller.current.first.id,
  ).first;
}
