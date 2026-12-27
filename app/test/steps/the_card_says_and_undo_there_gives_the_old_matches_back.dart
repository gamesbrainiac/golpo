import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/review/chapter_matches_screen.dart';

import '../support/fake_shift_port.dart';
import '../support/match_review_scenario.dart';

/// Usage: the card says {'6 later chapters moved too'} and Undo there gives the old matches back
Future<void> theCardSaysAndUndoThereGivesTheOldMatchesBack(
  WidgetTester tester,
  String sentence,
) async {
  expect(reviewScreen, findsNothing);
  expect(find.textContaining(sentence), findsOneWidget);
  final rows = reviewRig.port.rows;
  expect(rows.map((r) => r.text), [for (var i = 0; i < 12; i++) i]);
  await tester.tap(find.byKey(chapterMatchesUndoKey));
  await tester.pumpAndSettle();
  expect(reviewRig.port.rows, shiftedBook().review.rows);
  expect(find.byKey(chapterMatchesUndoBarKey), findsNothing);
}
