import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener scrolls away while listening works
Future<void> theListenerScrollsAwayWhileListeningWorks(
  WidgetTester tester,
) async {
  final tab = await openListeningTab(tester);
  tab.follow.rig.said.clear();
  await tab.follow.userDrag(tester, dy: 200);
  await tab.settle(tester);
}
