import 'package:flutter_test/flutter_test.dart';

import '../support/match_review_harness.dart';
import '../support/match_review_scenario.dart';

/// Usage: the user sets audio chapter {5} to text chapter {6} and returns
Future<void> theUserSetsAudioChapterToTextChapterAndReturns(
  WidgetTester tester,
  num audio,
  num text,
) async {
  await startReviewScenario(tester, reviewPort(), openScreen: true);
  await chooseForRow(
    tester,
    reviewRow(audio.toInt()),
    pickerEntry(text.toInt()),
  );
  reviewRig.router.pop();
  await tester.pumpAndSettle();
}
