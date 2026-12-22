import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_timer_harness.dart';

/// Usage: the user starts a sleep timer for the first time
Future<void> theUserStartsASleepTimerForTheFirstTime(
  WidgetTester tester,
) async {
  await startSleepTimer(tester, 30);
}
