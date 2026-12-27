import 'package:flutter_test/flutter_test.dart';

import '../support/match_review_scenario.dart';

/// Usage: the pair is saved as manual and the summary updates
Future<void> thePairIsSavedAsManualAndTheSummaryUpdates(
  WidgetTester tester,
) async {
  final row = reviewRig.port.rows[4];
  expect(row.text, 5);
  expect(row.manual, isTrue);
  // The later chapters moved with it, so the last one has no text chapter.
  // The card behind the screen shows the new summary.
  expect(find.text('23 of 24 audio chapters matched'), findsOneWidget);
}
