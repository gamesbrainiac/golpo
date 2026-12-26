import 'package:flutter_test/flutter_test.dart';

import '../support/live_activity_harness.dart';

/// Usage: the Live Activity is shown
///
/// A download of one book is moving, with two more queued, and the activity
/// for the queue is on the lock screen.
Future<void> theLiveActivityIsShown(WidgetTester tester) async {
  final world = liveActivityWorld;
  final item = world.s.item('Dracula', totalMb: 100, percent: 40);
  world.focus = item;
  await world.setQueue([item], tester);
  expect(world.platform.showing, isTrue);
}
