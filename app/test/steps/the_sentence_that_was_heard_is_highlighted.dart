import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';

import '../support/listening_tab_harness.dart';
import '../support/reader_highlight_checks.dart';

/// Usage: the sentence that was heard is highlighted
Future<void> theSentenceThatWasHeardIsHighlighted(WidgetTester tester) async {
  final tab =
      listeningTabOrNull ?? await openListeningTab(tester, sentences: true);
  tab.follow.rig.said.clear();
  await tester.tap(find.byKey(findMyPlaceKey));
  for (var i = 0; i < 60 && markedText(tester) == null; i++) {
    await tab.let(tester, const Duration(milliseconds: 100));
  }
  expect(markedText(tester), tab.heardSentence);
}
