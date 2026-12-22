import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';

/// Usage: the visible progress updates at most {2} times per second
Future<void> theVisibleProgressUpdatesAtMostTimesPerSecond(
  WidgetTester tester,
  num param1,
) async {
  // The updates took 5 seconds of fake time; one more may open the window.
  const seconds = 5;
  expect(
    downloadsScenario.visibleUpdates,
    lessThanOrEqualTo(param1 * seconds + 1),
  );
  expect(downloadsScenario.visibleUpdates, greaterThan(1));
}
