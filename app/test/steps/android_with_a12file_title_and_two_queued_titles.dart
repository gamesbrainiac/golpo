import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/progress_notification_harness.dart';

/// Usage: Android with a 12-file title and two queued titles
///
/// A title of 12 files of 10 MB each (the item's bytes are those of all its
/// files) at its start, and two queued titles.
Future<void> androidWithA12fileTitleAndTwoQueuedTitles(
  WidgetTester tester,
) async {
  final world = progressNotificationWorld;
  await world.start(tester);
  final title = world.s.item('Twelve Files', totalMb: 120, bytesDone: 0);
  world
    ..focus = title
    ..rest = [
      for (final t in ['Emma', 'Persuasion'])
        world.s.item(t, state: DownloadEntryState.queued),
    ];
  await world.setQueue(tester, [title, ...world.rest]);
  expect(world.platform.showing, isTrue);
}
