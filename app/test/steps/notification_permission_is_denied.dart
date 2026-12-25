import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/notification_harness.dart';

/// Usage: notification permission is denied
///
/// The platform refuses, and answers a prompt with a refusal too.
Future<void> notificationPermissionIsDenied(WidgetTester tester) async {
  testNotifier
    ..current = NotificationPermissionStatus.denied
    ..answer = NotificationPermissionStatus.denied;
}
