import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/review/review_strings.dart';

import '../support/match_review_scenario.dart';

/// Usage: that chapter is unmatched and stays unmatched on re-matching
Future<void> thatChapterIsUnmatchedAndStaysUnmatchedOnRematching(
  WidgetTester tester,
) async {
  final row = reviewRig.port.rows[0];
  expect(row.text, isNull);
  expect(find.text(ChapterReviewText.notMatched), findsOneWidget);
  // Saved as a manual row, which a re-match keeps (core: chapter_matcher
  // tests); loading again shows it unchanged.
  expect(row.manual, isTrue);
  final again = await reviewRig.port.load('b1');
  expect(again.snapshot!.rows[0].text, isNull);
  expect(again.snapshot!.rows[0].manual, isTrue);
}
