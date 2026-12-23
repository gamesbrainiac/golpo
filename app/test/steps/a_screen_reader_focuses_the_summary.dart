import 'package:flutter_test/flutter_test.dart';

import '../support/match_review_harness.dart';
import '../support/match_review_scenario.dart';
import '../support/player_ui_harness.dart';

/// Usage: a screen reader focuses the summary
///
/// The card shows 20 of 24 audio chapters matched with 3 to check; the node
/// a screen reader focuses is the card's merged summary.
Future<void> aScreenReaderFocusesTheSummary(WidgetTester tester) async {
  await startReviewScenario(
    tester,
    reviewPort(uncertain: {1, 3, 5}, none: {for (var i = 20; i < 24; i++) i}),
  );
  ensureScreenReader(tester);
  playerScenario.focusedNode = tester.getSemantics(
    find.text('20 of 24 audio chapters matched, 3 to check'),
  );
}
