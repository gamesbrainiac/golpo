import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/shift/shift_suggestion.dart';

import '../support/fake_shift_port.dart';
import '../support/match_review_scenario.dart';

/// Usage: the card and the review screen say {'From audio chapter 6 on, the text seems to be one chapter off.'} and no match has moved
Future<void> theCardAndTheReviewScreenSayAndNoMatchHasMoved(
  WidgetTester tester,
  String line,
) async {
  final said = find.descendant(
    of: find.byKey(shiftSuggestionKey),
    matching: find.text(line),
  );
  expect(said, findsOneWidget);
  await openReviewFromCard(tester);
  expect(reviewScreen, findsOneWidget);
  expect(said, findsOneWidget);
  expect(reviewRig.port.rows, shiftedBook().review.rows);
  expect(reviewRig.said, isEmpty, reason: 'the line is quiet');
}
