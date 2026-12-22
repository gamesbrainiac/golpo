import 'package:flutter_test/flutter_test.dart';

import '../support/match_review_scenario.dart';

/// Usage: the pair is saved as manual and the summary updates
Future<void> thePairIsSavedAsManualAndTheSummaryUpdates(
  WidgetTester tester,
) async {
  final row = reviewRig.port.rows[4];
  expect(row.text, 5);
  expect(row.manual, isTrue);
  // Audio chapter 6 held text chapter 6 automatically and lost it.
  // The card behind the screen shows the new summary.
  expect(find.text('23 of 24 audio chapters matched'), findsOneWidget);
}
