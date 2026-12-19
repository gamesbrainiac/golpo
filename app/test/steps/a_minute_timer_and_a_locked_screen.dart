import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_timer_harness.dart';

/// Usage: a {5} minute timer and a locked screen
///
/// The timer runs and the app goes to the background, as it does when the
/// screen locks. The timer lives with the engine, not with a screen.
Future<void> aMinuteTimerAndALockedScreen(
  WidgetTester tester,
  num param1,
) async {
  await startSleepTimer(tester, param1.toInt());
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  await tester.pump();
}
