import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/sleep_countdown_harness.dart';
import '../support/sleep_timer_harness.dart';

/// Usage: the timer fires
///
/// Time passes until the running timer ends and its expiry has run.
Future<void> theTimerFires(WidgetTester tester) async {
  final timer = await appSleepTimer(tester);
  await passSleepTime(tester, timer.remaining + const Duration(seconds: 1));
  expect(timer.state.status, SleepTimerStatus.expired);
}
