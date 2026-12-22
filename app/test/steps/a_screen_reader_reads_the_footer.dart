import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_a11y_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: a screen reader reads the footer
Future<void> aScreenReaderReadsTheFooter(WidgetTester tester) async {
  await screenReaderOnDownloads(tester);
  playerScenario.focusedNode = tester.getSemantics(
    find.bySemanticsLabel(RegExp(r'in progress')),
  );
}
