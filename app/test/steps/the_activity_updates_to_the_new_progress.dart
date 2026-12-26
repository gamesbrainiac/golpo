import 'package:flutter_test/flutter_test.dart';

import '../support/live_activity_harness.dart';

/// Usage: the activity updates to the new progress
Future<void> theActivityUpdatesToTheNewProgress(WidgetTester tester) async {
  final updates = liveActivityWorld.platform.updates;
  expect(updates, hasLength(1));
  expect(updates.single.percent, 40);
}
