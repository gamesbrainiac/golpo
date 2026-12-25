import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_countdown_harness.dart';
import '../support/sleep_timer_harness.dart';

/// Usage: a timer runs
///
/// A 15 minute timer runs on the playing book, through its last minutes and
/// until it fires.
Future<void> aTimerRuns(WidgetTester tester) async {
  await startSleepTimer(tester, 15);
  await letTimerFire(tester);
}
