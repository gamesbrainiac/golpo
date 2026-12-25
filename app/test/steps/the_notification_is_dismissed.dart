import 'package:flutter_test/flutter_test.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: the notification is dismissed
Future<void> theNotificationIsDismissed(WidgetTester tester) async {
  expect(outcomeWorld.bookId, isNotNull);
  expect(shownFinishedNotification, isNull);
}
