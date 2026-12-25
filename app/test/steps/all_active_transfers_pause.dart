import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/progress_notification_harness.dart';

/// Usage: all active transfers pause
///
/// Every active title was paused through the Downloads controller (the
/// path the tab uses); the scripted queue then shows them paused, as the
/// manager does.
Future<void> allActiveTransfersPause(WidgetTester tester) async {
  final world = progressNotificationWorld;
  final queue = world.controller.current;
  final active = [
    for (final i in queue)
      if (i.entry.state == DownloadEntryState.active) i.id,
  ];
  expect(active, hasLength(2));
  expect(world.controller.calls, [for (final id in active) 'pause:$id']);
  await world.setQueue(tester, [
    for (final i in queue)
      active.contains(i.id) ? world.s.inState(i, DownloadEntryState.paused) : i,
  ]);
}
