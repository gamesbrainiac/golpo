import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/shift/shift_suggestion.dart';

import '../support/fake_shift_port.dart';
import '../support/match_review_scenario.dart';

/// Usage: the user accepts the suggested correction on the card
Future<void> theUserAcceptsTheSuggestedCorrectionOnTheCard(
  WidgetTester tester,
) async {
  final shift = shiftedBook();
  await startReviewScenario(tester, shift.review, shift: shift);
  await tester.tap(find.byKey(shiftApplyKey));
  await tester.pumpAndSettle();
}
