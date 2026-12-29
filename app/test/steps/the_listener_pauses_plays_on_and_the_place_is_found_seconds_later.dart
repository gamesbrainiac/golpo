import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';
import '../support/reader_highlight_checks.dart';

/// Usage: the listener pauses, plays on, and the place is found {8} seconds later
Future<void> theListenerPausesPlaysOnAndThePlaceIsFoundSecondsLater(
  WidgetTester tester,
  num param1,
) async {
  final tab = listeningTab;
  tab.recogniser.answer = null;
  await tab.pause(tester);
  tab.follow.setPlaying(true);
  await tab.playOnFor(tester, Duration(seconds: param1.toInt()));
  expect(markedText(tester), isNull);
  tab.recogniser.complete(tab.hear(tab.recogniser.requests.single));
  await tab.untilMarked(tester);
}
