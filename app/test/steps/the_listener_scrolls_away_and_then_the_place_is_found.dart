import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener scrolls away and then the place is found
Future<void> theListenerScrollsAwayAndThenThePlaceIsFound(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  await tab.follow.userDrag(tester, dy: 200);
  tab.follow.marked = tab.follow.controller.location;
  tab.recogniser.complete(tab.hear(tab.recogniser.requests.single));
  await tab.settle(tester);
  expect(tab.ear(tester).state, EarState.found);
}
