import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_timer_harness.dart';

/// Usage: a timer is running
///
/// The book plays and a 15 minute timer runs on it.
Future<void> aTimerIsRunning(WidgetTester tester) async {
  await startSleepTimer(tester, 15);
}
