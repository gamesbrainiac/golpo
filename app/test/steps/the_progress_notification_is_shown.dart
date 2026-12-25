import 'package:flutter_test/flutter_test.dart';

import '../support/progress_notification_harness.dart';

/// Usage: the progress notification is shown
Future<void> theProgressNotificationIsShown(WidgetTester tester) async {
  final world = progressNotificationWorld;
  await world.titleAt(tester);
  expect(world.platform.showing, isTrue);
}
