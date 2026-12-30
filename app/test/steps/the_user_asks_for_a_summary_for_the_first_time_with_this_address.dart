import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';

import '../support/recap_harness.dart';

/// Usage: the user asks for a summary for the first time with this address
Future<void> theUserAsksForASummaryForTheFirstTimeWithThisAddress(
  WidgetTester tester,
) async {
  await openRecapPlayer(tester, consent: false);
  await openRecapTab(tester);
  await tapRecap(tester, recapWriteKey);
}
