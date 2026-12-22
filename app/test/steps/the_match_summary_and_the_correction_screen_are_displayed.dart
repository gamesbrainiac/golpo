import 'package:flutter_test/flutter_test.dart';

import '../support/match_review_harness.dart';
import '../support/match_review_scenario.dart';

/// Usage: the match summary and the correction screen are displayed
Future<void> theMatchSummaryAndTheCorrectionScreenAreDisplayed(
  WidgetTester tester,
) async {
  await startReviewScenario(tester, reviewPort(uncertain: {1}));
  await openReviewFromCard(tester);
  expect(reviewScreen, findsOneWidget);
}
