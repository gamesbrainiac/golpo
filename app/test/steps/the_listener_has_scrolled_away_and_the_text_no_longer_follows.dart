import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener has scrolled away and the text no longer follows
Future<void> theListenerHasScrolledAwayAndTheTextNoLongerFollows(
  WidgetTester tester,
) async {
  final tab = await openListeningTab(tester);
  await tab.follow.userDrag(tester, dy: 200);
  await tab.settle(tester);
  expect(tab.following, isFalse);
  tab.mark(tester);
}
