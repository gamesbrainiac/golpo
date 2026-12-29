import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';
import '../support/reader_highlight_checks.dart';

/// Usage: the sentence that was heard is highlighted
Future<void> theSentenceThatWasHeardIsHighlighted(WidgetTester tester) async {
  final tab =
      listeningTabOrNull ?? await openListeningTab(tester, sentences: true);
  tab.follow.rig.said.clear();
  tab.follow.setPlaying(false);
  await tab.untilMarked(tester);
  expect(markedText(tester), tab.heardSentence);
}
