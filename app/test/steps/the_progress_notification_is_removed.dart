import 'package:flutter_test/flutter_test.dart';

import '../support/progress_notification_harness.dart';

/// Usage: the progress notification is removed
Future<void> theProgressNotificationIsRemoved(WidgetTester tester) async {
  final platform = progressNotificationWorld.platform;
  expect(platform.showing, isFalse);
  expect(platform.clears, 1);
}
