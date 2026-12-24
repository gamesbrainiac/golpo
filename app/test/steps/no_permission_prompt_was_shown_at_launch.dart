import 'package:flutter_test/flutter_test.dart';

import '../support/download_notification_harness.dart';

/// Usage: no permission prompt was shown at launch
///
/// What the Given step counted when the app came up, before any download.
Future<void> noPermissionPromptWasShownAtLaunch(WidgetTester tester) async {
  expect(promptsAtLaunch, 0);
}
