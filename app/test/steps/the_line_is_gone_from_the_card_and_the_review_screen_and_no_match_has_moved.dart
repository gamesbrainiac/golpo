import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/shift/shift_suggestion.dart';

import '../support/fake_shift_port.dart';
import '../support/match_review_scenario.dart';

/// Usage: the line is gone from the card and the review screen and no match has moved
Future<void> theLineIsGoneFromTheCardAndTheReviewScreenAndNoMatchHasMoved(
  WidgetTester tester,
) async {
  expect(find.byKey(shiftSuggestionKey), findsNothing);
  await openReviewFromCard(tester);
  expect(reviewScreen, findsOneWidget);
  expect(find.byKey(shiftSuggestionKey), findsNothing);
  expect(reviewRig.port.rows, shiftedBook().review.rows);
}
