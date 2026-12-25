import 'package:flutter_test/flutter_test.dart';

import '../support/notification_harness.dart';

/// Usage: no notification or Live Activity is posted
///
/// Nothing was even tried on any channel. There is no Live Activity surface
/// in the app yet (task 3.28), so there is none to post.
Future<void> noNotificationOrLiveActivityIsPosted(WidgetTester tester) async {
  expect(testNotifier.shown, isEmpty);
  expect(testNotifier.active, isEmpty);
}
