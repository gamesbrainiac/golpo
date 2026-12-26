import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/live_activity_harness.dart';

/// Usage: the queue empties
///
/// The one title finishes and nothing else waits.
Future<void> theQueueEmpties(WidgetTester tester) async {
  final world = liveActivityWorld;
  final item = world.focus!;
  await world.setQueue([
    world.s.inState(item, DownloadEntryState.finished),
  ], tester);
}
