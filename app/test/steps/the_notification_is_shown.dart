import 'package:flutter_test/flutter_test.dart';

import '../support/progress_notification_harness.dart';

/// Usage: the notification is shown
Future<void> theNotificationIsShown(WidgetTester tester) async {
  final world = progressNotificationWorld;
  await world.settle(tester);
  expect(world.platform.showing, isTrue);
}
