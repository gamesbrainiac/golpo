import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/notification_harness.dart';
import '../support/shell_harness.dart';

/// Usage: iOS and permission never requested
///
/// The notifier answers like iOS before the first prompt (not allowed, the
/// prompt will be granted). The app is launched here, and no prompt may have
/// appeared by then.
Future<void> iosAndPermissionNeverRequested(WidgetTester tester) async {
  testNotifier
    ..current = NotificationPermissionStatus.denied
    ..answer = NotificationPermissionStatus.granted;
  await ensureGolpoApp(tester);
  expect(testNotifier.requests, 0, reason: 'no prompt at app launch');
}
