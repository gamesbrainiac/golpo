import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_countdown_harness.dart';

/// Usage: the sleep timer notification type is on
///
/// The "Sleep timer" switch is on in the settings store (the default).
Future<void> theSleepTimerNotificationTypeIsOn(WidgetTester tester) async {
  await turnSleepNotificationsOn(tester);
}
