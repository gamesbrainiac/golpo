import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the page does not move, and the text goes to the found place when following is turned on again
Future<void>
thePageDoesNotMoveAndTheTextGoesToTheFoundPlaceWhenFollowingIsTurnedOnAgain(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(tab.follow.controller.location, tab.follow.marked);
  expect(tab.following, isFalse);
  // The ear turns it on, before it has listened again.
  tab.recogniser.answer = null;
  await tab.tap(tester, findMyPlaceKey);
  tab.expectBackAt(tester, 1, narratedBlock);
}
