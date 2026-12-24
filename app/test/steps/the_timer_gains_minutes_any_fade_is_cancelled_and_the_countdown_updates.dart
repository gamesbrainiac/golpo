import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/sleep_countdown_harness.dart';
import '../support/sleep_timer_harness.dart';

/// Usage: the timer gains {10} minutes, any fade is cancelled and the countdown updates
///
/// The scenario's countdown stood at 5 minutes: it now has 15, no fade
/// lowers the gain, and the notification reads the longer time.
Future<void> theTimerGainsMinutesAnyFadeIsCancelledAndTheCountdownUpdates(
  WidgetTester tester,
  num param1,
) async {
  final timer = await appSleepTimer(tester);
  expect(
    timer.remaining,
    sleepCountdownWindow + Duration(minutes: param1.toInt()),
  );
  expect(countdownNotification()!.body, sleepCountdownText(timer.remaining));
  final engine = await appEngine(tester);
  expect(engine.fadeGain, 1.0);
}
