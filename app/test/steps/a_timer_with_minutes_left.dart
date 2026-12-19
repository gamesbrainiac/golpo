import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_timer_harness.dart';

/// Usage: a timer with {10} minutes left
///
/// A timer started now has all its minutes left (a preset length).
Future<void> aTimerWithMinutesLeft(WidgetTester tester, num param1) async {
  await startSleepTimer(tester, param1.toInt());
}
