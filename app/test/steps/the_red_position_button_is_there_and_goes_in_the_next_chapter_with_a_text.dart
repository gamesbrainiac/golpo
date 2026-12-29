import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/follow_harness.dart';
import '../support/listening_tab_harness.dart';

/// Usage: the red position button is there, and goes in the next chapter with a text
Future<void> theRedPositionButtonIsThereAndGoesInTheNextChapterWithAText(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  // Checks the red as well.
  expect(followIndicatorText(tester), kFollowNoMatchLabel);
  tab.follow.audio(3);
  await tab.settle(tester);
  expect(tab.positionButton, [false, true, false]);
}
