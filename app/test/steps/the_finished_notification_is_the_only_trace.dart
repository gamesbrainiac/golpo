import 'package:flutter_test/flutter_test.dart';

import '../support/live_activity_harness.dart';

/// Usage: the finished notification is the only trace
///
/// The activity side of it: after the end nothing is started or updated
/// again. (The finished notification itself is checked by
/// `notification_actions_test.dart`, task 3.29.)
Future<void> theFinishedNotificationIsTheOnlyTrace(WidgetTester tester) async {
  final world = liveActivityWorld;
  expect(world.platform.calls.last, 'end');
  expect(world.platform.count('start'), 1);
  expect(world.platform.count('end'), 1);
  expect(world.platform.showing, isFalse);
}
