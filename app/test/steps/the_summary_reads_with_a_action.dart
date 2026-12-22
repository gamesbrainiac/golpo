import 'package:flutter_test/flutter_test.dart';

import '../support/match_review_scenario.dart';

/// Usage: the summary reads {'20 of 24 audio chapters matched, 3 to check'} with a {'Review chapter matches'} action
Future<void> theSummaryReadsWithAAction(
  WidgetTester tester,
  String sentence,
  String action,
) async {
  expect(find.text(sentence), findsOneWidget, reason: 'the card');
  expect(find.text(action), findsOneWidget, reason: 'the action');
  await openReviewFromCard(tester);
  expect(
    find.descendant(of: reviewScreen, matching: find.text(sentence)),
    findsOneWidget,
    reason: 'the screen',
  );
}
