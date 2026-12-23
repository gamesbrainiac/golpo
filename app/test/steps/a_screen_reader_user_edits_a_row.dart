import 'package:flutter_test/flutter_test.dart';

import '../support/match_review_harness.dart';
import '../support/match_review_scenario.dart';
import '../support/player_ui_harness.dart';

/// Usage: a screen reader user edits a row
///
/// The screen is open over 24 chapters whose text chapters are named
/// "Chapter n" too, with the screen reader on.
Future<void> aScreenReaderUserEditsARow(WidgetTester tester) async {
  await startReviewScenario(
    tester,
    reviewPort(textPrefix: 'Chapter'),
    openScreen: true,
  );
  ensureScreenReader(tester);
}
