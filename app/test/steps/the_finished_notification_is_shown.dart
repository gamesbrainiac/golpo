import 'package:flutter_test/flutter_test.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: the finished notification is shown
Future<void> theFinishedNotificationIsShown(WidgetTester tester) async {
  await settleOutcome(tester);
  expect(shownFinishedNotification, isNotNull);
}
