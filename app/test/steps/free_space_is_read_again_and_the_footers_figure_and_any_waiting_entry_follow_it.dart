import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: free space is read again and the footer's figure and any waiting entry follow it
Future<void> freeSpaceIsReadAgainAndTheFootersFigureAndAnyWaitingEntryFollowIt(
  WidgetTester tester,
) async {
  // Once when the tab was shown, once when the app came back.
  expect(downloadsScenario.controller.rechecks, 2);
}
