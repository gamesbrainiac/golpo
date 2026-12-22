import 'package:flutter_test/flutter_test.dart';

import '../support/match_review_scenario.dart';

/// Usage: the card and the correction screen show {'24 of 24 audio chapters matched'}
Future<void> theCardAndTheCorrectionScreenShow(
  WidgetTester tester,
  String sentence,
) async {
  expect(find.text(sentence), findsOneWidget, reason: 'the card');
  await openReviewFromCard(tester);
  expect(reviewScreen, findsOneWidget);
  expect(
    find.descendant(of: reviewScreen, matching: find.text(sentence)),
    findsOneWidget,
    reason: 'the screen',
  );
}
