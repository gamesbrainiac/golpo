import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_countdown_harness.dart';

/// Usage: the countdown notification is removed
Future<void> theCountdownNotificationIsRemoved(WidgetTester tester) async {
  expect(countdownNotification(), isNull);
}
