import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/sleep_timer_harness.dart';

/// Usage: no timer is active
///
/// The restarted app's sleep timer is idle: nothing was restored.
Future<void> noTimerIsActive(WidgetTester tester) async {
  final timer = await appSleepTimer(tester);
  expect(timer.state, SleepTimerState.idle);
}
