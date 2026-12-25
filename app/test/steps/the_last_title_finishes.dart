import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/progress_notification_harness.dart';

/// Usage: the last title finishes
Future<void> theLastTitleFinishes(WidgetTester tester) async {
  final world = progressNotificationWorld;
  final last = await world.titleAt(tester, queued: 0);
  expect(world.platform.showing, isTrue);
  await world.setQueue(tester, [
    world.s.inState(
      world.s.moved(last, last.totalBytes),
      DownloadEntryState.finished,
    ),
  ]);
}
