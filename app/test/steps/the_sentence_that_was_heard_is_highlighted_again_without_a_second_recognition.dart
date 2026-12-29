import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';
import '../support/reader_highlight_checks.dart';

/// Usage: the sentence that was heard is highlighted again, without a second recognition
Future<void> theSentenceThatWasHeardIsHighlightedAgainWithoutASecondRecognition(
  WidgetTester tester,
) async {
  expect(markedText(tester), listeningTab.heardSentence);
  expect(listeningTab.recogniser.requests, hasLength(1));
}
