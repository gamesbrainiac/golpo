import 'package:flutter_test/flutter_test.dart';

import '../support/progress_notification_harness.dart';

/// Usage: the service stops
///
/// The foreground service is the transfer workers' own (WorkManager runs it
/// exactly while a worker runs; the owner's device checklist confirms it on
/// the tablet): here, nothing is asked of the native side after the clear,
/// so no worker is started and no summary brings the notification back.
Future<void> theServiceStops(WidgetTester tester) async {
  final world = progressNotificationWorld;
  final sent = world.platform.published.length;
  world.s.clock.advance(const Duration(seconds: 5));
  await world.settle(tester);
  expect(world.platform.published.length, sent);
  expect(world.platform.showing, isFalse);
  expect(world.controller.calls, isEmpty);
}
