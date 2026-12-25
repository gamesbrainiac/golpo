import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_countdown_harness.dart';

/// Usage: the sleep timer notification type is off
Future<void> theSleepTimerNotificationTypeIsOff(WidgetTester tester) async {
  await setSleepNotifications(tester, on: false);
}
