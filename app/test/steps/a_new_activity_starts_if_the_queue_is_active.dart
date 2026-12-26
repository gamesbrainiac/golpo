import 'package:flutter_test/flutter_test.dart';

import '../support/live_activity_harness.dart';

/// Usage: a new activity starts if the queue is active
Future<void> aNewActivityStartsIfTheQueueIsActive(WidgetTester tester) async {
  final platform = liveActivityWorld.platform;
  expect(platform.count('start'), 2);
  expect(platform.showing, isTrue);
  expect(platform.started.last.percent, 60);
}
