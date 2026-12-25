import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_countdown_harness.dart';

/// Usage: the countdown notification is inspected
///
/// The notification is read as its title, body and buttons; the next step
/// checks those words. Nothing to do here but check it is on screen.
Future<void> theCountdownNotificationIsInspected(WidgetTester tester) async {
  expect(
    countdownNotification(),
    isNotNull,
    reason: 'no countdown notification is shown',
  );
}
