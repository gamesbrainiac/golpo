import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_countdown_harness.dart';

/// Usage: the countdown notification is shown with {4} minutes left
///
/// A timer is moved until [param1] minutes remain and its countdown
/// notification says so in words.
Future<void> theCountdownNotificationIsShownWithMinutesLeft(
  WidgetTester tester,
  num param1,
) async {
  await timerWithLeft(tester, Duration(seconds: (param1 * 60).round()));
  final note = countdownNotification();
  expect(note, isNotNull, reason: 'no countdown notification is shown');
  expect(note!.body, '${param1.toInt()} minutes left');
}
