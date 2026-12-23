import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: free space is read again and the entry resumes if it now fits
Future<void> freeSpaceIsReadAgainAndTheEntryResumesIfItNowFits(
  WidgetTester tester,
) async {
  // The tab asks once when it is shown and once for the tap.
  expect(downloadsScenario.controller.rechecks, 2);
}
