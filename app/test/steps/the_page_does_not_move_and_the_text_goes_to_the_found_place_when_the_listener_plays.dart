import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the page does not move, and the text goes to the found place when the listener plays
Future<void>
thePageDoesNotMoveAndTheTextGoesToTheFoundPlaceWhenTheListenerPlays(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(tab.follow.controller.location, tab.follow.marked);
  expect(tab.following, isFalse);
  await tab.play(tester);
  tab.expectBackAt(tester, 1, narratedBlock);
}
