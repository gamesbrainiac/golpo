import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener pauses and stays paused for one second
Future<void> theListenerPausesAndStaysPausedForOneSecond(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  tab.follow.setPlaying(false);
  await tester.pump(const Duration(milliseconds: 900));
  expect(tab.recogniser.requests, isEmpty);
  await tab.settle(tester);
}
