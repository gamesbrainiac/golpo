import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/follow_harness.dart';
import '../support/listening_tab_harness.dart';

/// Usage: the red position button is beside the ear, and goes in the next chapter with a text
Future<void> theRedPositionButtonIsBesideTheEarAndGoesInTheNextChapterWithAText(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  // Checks the red as well.
  expect(followIndicatorText(tester), kFollowNoMatchLabel);
  expect(tab.ear(tester).onListen, isNotNull);
  tab.follow.audio(3);
  await tab.settle(tester);
  expect(tab.positionButton, [false, true, false]);
}
