import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/sleep_countdown_harness.dart';

/// Usage: a timer enters its final minutes and later fires
Future<void> aTimerEntersItsFinalMinutesAndLaterFires(
  WidgetTester tester,
) async {
  await timerWithLeft(tester, sleepCountdownWindow);
  await letTimerFire(tester);
}
