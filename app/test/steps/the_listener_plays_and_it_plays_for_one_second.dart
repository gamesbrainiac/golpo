import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener plays and it plays for one second
Future<void> theListenerPlaysAndItPlaysForOneSecond(WidgetTester tester) async {
  final tab = listeningTab;
  tab.follow.setPlaying(true);
  await tester.pump(const Duration(milliseconds: 900));
  expect(tab.recogniser.requests, isEmpty);
  await tab.settle(tester);
}
