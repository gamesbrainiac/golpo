import 'package:flutter_test/flutter_test.dart';

import '../support/notification_harness.dart';

/// Usage: the first sleep timer notification is shown
Future<void> theFirstSleepTimerNotificationIsShown(WidgetTester tester) async {
  expect(await showFirstSleepTimerNotification(tester), isTrue);
}
