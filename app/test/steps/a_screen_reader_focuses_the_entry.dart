import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_a11y_harness.dart';
import '../support/downloads_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: a screen reader focuses the entry
Future<void> aScreenReaderFocusesTheEntry(WidgetTester tester) async {
  await screenReaderOnDownloads(tester);
  playerScenario.focusedNode = rowInfoNode(
    tester,
    downloadsScenario.titleOnScreen!,
  );
}
