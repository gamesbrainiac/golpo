import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener has scrolled away, the text no longer follows and the book is paused
Future<void> theListenerHasScrolledAwayTheTextNoLongerFollowsAndTheBookIsPaused(
  WidgetTester tester,
) async {
  final tab = await openListeningTab(tester);
  await tab.follow.userDrag(tester, dy: 200);
  await tab.pauseUnheard(tester);
  expect(tab.following, isFalse);
  tab.mark(tester);
}
