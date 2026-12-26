import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/live_activity_harness.dart';

/// Usage: downloads run normally
///
/// The queue goes on whatever the activity does: it was never asked for,
/// and the title still moves.
Future<void> downloadsRunNormally(WidgetTester tester) async {
  final world = liveActivityWorld;
  final now = world.s.controller.current.single;
  expect(now.entry.state, DownloadEntryState.active);
  expect(now.percent, 20);
  expect(world.platform.count('start'), 0);
}
