import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/downloads/live_activity_channel.dart';

import '../support/live_activity_harness.dart';

/// Usage: the activity shows the last finished title for a few seconds, then ends
///
/// One `end` carrying the finished title (the system keeps it for a few
/// seconds, then removes it); nothing is shown afterwards.
Future<void> theActivityShowsTheLastFinishedTitleForAFewSecondsThenEnds(
  WidgetTester tester,
) async {
  final world = liveActivityWorld;
  expect(world.platform.ends, hasLength(1));
  final last = world.platform.ends.single!;
  expect(last.title, world.focus!.entry.title);
  expect(last.phase, LiveActivityPhase.finished);
  expect(world.platform.showing, isFalse);
}
