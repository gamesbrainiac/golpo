import 'package:flutter_test/flutter_test.dart';

import '../support/match_review_harness.dart';
import '../support/match_review_scenario.dart';
import '../support/player_ui_harness.dart';

/// Usage: a screen reader user corrects a chapter
///
/// Audio chapter 5 of 24 goes to text chapter 6, with the screen reader on.
Future<void> aScreenReaderUserCorrectsAChapter(WidgetTester tester) async {
  await startReviewScenario(tester, reviewPort(), openScreen: true);
  ensureScreenReader(tester);
  await chooseForRow(tester, reviewRow(5), pickerEntry(6));
}
