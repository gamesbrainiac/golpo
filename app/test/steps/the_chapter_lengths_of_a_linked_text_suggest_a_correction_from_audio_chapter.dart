import 'package:flutter_test/flutter_test.dart';

import '../support/fake_shift_port.dart';
import '../support/match_review_scenario.dart';

/// Usage: the chapter lengths of a linked text suggest a correction from audio chapter {6}
Future<void> theChapterLengthsOfALinkedTextSuggestACorrectionFromAudioChapter(
  WidgetTester tester,
  num number,
) async {
  final shift = shiftedBook();
  expect(shift.suggested!.audio, number - 1);
  await startReviewScenario(tester, shift.review, shift: shift);
}
