import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_timer_harness.dart';

/// Usage: a {15} minute timer is running
///
/// The book plays and a timer of that many minutes (a preset) runs on it.
Future<void> aMinuteTimerIsRunning(WidgetTester tester, num param1) async {
  await startSleepTimer(tester, param1.toInt());
}
