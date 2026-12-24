import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/download_notification_harness.dart';
import '../support/notification_harness.dart';
import '../support/shell_harness.dart';

/// Usage: iOS and notification permission was never requested
///
/// The notifier answers like iOS before the first prompt (not allowed, the
/// prompt will be granted). The app is launched here, and no prompt may have
/// appeared by then.
Future<void> iosAndNotificationPermissionWasNeverRequested(
  WidgetTester tester,
) async {
  addTearDown(resetDownloadNotificationState);
  testNotifier
    ..current = NotificationPermissionStatus.denied
    ..answer = NotificationPermissionStatus.granted;
  await ensureGolpoApp(tester);
  promptsAtLaunch = testNotifier.requests;
  expect(promptsAtLaunch, 0, reason: 'no prompt at app launch');
}
