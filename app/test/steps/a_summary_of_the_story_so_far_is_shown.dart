import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';

import '../support/recap_harness.dart';

/// Usage: a summary of the story so far is shown
Future<void> aSummaryOfTheStorySoFarIsShown(WidgetTester tester) async {
  await openRecapPlayer(tester, heard: 2.5);
  await openRecapTab(tester);
  await tapRecap(tester, recapWriteKey);
}
