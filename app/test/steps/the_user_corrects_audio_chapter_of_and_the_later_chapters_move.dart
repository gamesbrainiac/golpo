import 'package:flutter_test/flutter_test.dart';

import '../support/match_review_harness.dart';
import '../support/match_review_scenario.dart';

/// Usage: the user corrects audio chapter {12} of {24} and the later chapters move
///
/// The chapter goes to the text chapter after its automatic one.
Future<void> theUserCorrectsAudioChapterOfAndTheLaterChaptersMove(
  WidgetTester tester,
  num audio,
  num count,
) async {
  final port = reviewPort(audio: count.toInt());
  await startReviewScenario(tester, port, openScreen: true);
  await chooseForRow(
    tester,
    reviewRow(audio.toInt()),
    pickerEntry(audio.toInt() + 1),
  );
  for (var i = audio.toInt(); i < count - 1; i++) {
    expect(port.rows[i].text, i + 1);
    expect(port.rows[i].manual, isFalse);
  }
}
