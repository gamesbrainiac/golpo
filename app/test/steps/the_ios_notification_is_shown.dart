import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_countdown_harness.dart';

/// Usage: the iOS notification is shown
///
/// "Dracula" plays on iOS with a timer, the app goes to the background and
/// the timer fires.
Future<void> theIosNotificationIsShown(WidgetTester tester) async {
  await iosPausedNotificationShown(tester);
  expect(pausedNotification(), isNotNull);
}
