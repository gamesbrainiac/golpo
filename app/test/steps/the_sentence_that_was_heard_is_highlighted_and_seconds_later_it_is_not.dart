import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';
import '../support/reader_highlight_checks.dart';

/// Usage: the sentence that was heard is highlighted, and {3} seconds later it is not
Future<void> theSentenceThatWasHeardIsHighlightedAndSecondsLaterItIsNot(
  WidgetTester tester,
  num param1,
) async {
  final tab = listeningTab;
  expect(markedText(tester), tab.heardSentence);
  await tab.let(tester, Duration(milliseconds: param1.toInt() * 1000 + 400));
  expect(markedText(tester), isNull);
}
