import 'package:flutter_test/flutter_test.dart';

import '../support/progress_notification_harness.dart';

/// Usage: the action becomes {'Resume'}
Future<void> theActionBecomes(WidgetTester tester, String param1) async {
  final shown = progressNotificationWorld.platform.shown;
  expect(shown.actionLabel, param1);
  expect(shown.paused, isTrue);
}
