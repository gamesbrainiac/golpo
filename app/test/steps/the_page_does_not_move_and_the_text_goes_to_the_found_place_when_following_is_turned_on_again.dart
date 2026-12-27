import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';
import '../support/listening_tab_harness.dart';

/// Usage: the page does not move, and the text goes to the found place when following is turned on again
Future<void>
thePageDoesNotMoveAndTheTextGoesToTheFoundPlaceWhenFollowingIsTurnedOnAgain(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(tab.follow.controller.location, tab.follow.marked);
  expect(tab.following, isFalse);
  await tab.follow.tapIndicator(tester);
  await tab.settle(tester);
  expect(tab.follow.markerBlock(tester), tab.follow.global(1, narratedBlock));
}
