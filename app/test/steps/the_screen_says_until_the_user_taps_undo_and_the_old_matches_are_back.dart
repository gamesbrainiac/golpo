import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/review/chapter_matches_screen.dart';

import '../support/match_review_scenario.dart';

/// Usage: the screen says {'11 later chapters moved too'} until the user taps Undo, and the old matches are back
Future<void> theScreenSaysUntilTheUserTapsUndoAndTheOldMatchesAreBack(
  WidgetTester tester,
  String sentence,
) async {
  await tester.pump(const Duration(minutes: 10));
  expect(find.textContaining(sentence), findsOneWidget);
  await tester.tap(find.byKey(chapterMatchesUndoKey));
  await tester.pumpAndSettle();
  expect(find.byKey(chapterMatchesUndoBarKey), findsNothing);
  final rows = reviewRig.port.rows;
  expect(rows.map((r) => r.text), [for (var i = 0; i < rows.length; i++) i]);
  expect(rows.where((r) => r.manual), isEmpty);
}
