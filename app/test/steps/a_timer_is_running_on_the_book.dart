import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';
import '../support/sleep_timer_harness.dart';

/// Usage: a timer is running on the book {'Dracula'}
///
/// The book of that title plays and a 15 minute timer runs on it.
Future<void> aTimerIsRunningOnTheBook(
  WidgetTester tester,
  String param1,
) async {
  playerScenario.title = param1;
  await startSleepTimer(tester, 15);
}
