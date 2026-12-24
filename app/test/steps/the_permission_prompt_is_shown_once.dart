import 'package:flutter_test/flutter_test.dart';

import '../support/download_notification_harness.dart';
import '../support/notification_harness.dart';

/// Usage: the permission prompt is shown once
///
/// One prompt for the first download; a second download, even of another
/// title, asks for nothing.
Future<void> thePermissionPromptIsShownOnce(WidgetTester tester) async {
  expect(testNotifier.requests, 1);
  await startDownload(tester);
  expect(testNotifier.requests, 1);
}
