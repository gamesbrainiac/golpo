import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/sleep_countdown_harness.dart';

/// Usage: the countdown notification is shown
///
/// A timer runs with 5 minutes left and its countdown notification is up.
Future<void> theCountdownNotificationIsShown(WidgetTester tester) async {
  await timerWithLeft(tester, sleepCountdownWindow);
  expect(countdownNotification(), isNotNull);
}
