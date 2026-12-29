import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';
import '../support/reader_highlight_checks.dart';

/// Usage: the sentence the audio has reached by then is highlighted, not the one that was heard
Future<void>
theSentenceTheAudioHasReachedByThenIsHighlightedNotTheOneThatWasHeard(
  WidgetTester tester,
) async {
  // Word 30 was heard; the audio is 8 words on.
  final tab = listeningTab;
  final reached = tab.wordsOf(1, narratedBlock, 30, 40);
  expect(reached, isNot(tab.heardSentence));
  expect(markedText(tester), reached);
}
