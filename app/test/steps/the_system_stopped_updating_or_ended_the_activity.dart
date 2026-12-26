import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/downloads/live_activity_channel.dart';

import '../support/live_activity_harness.dart';

/// Usage: the system stopped updating or ended the activity
///
/// The activity was shown; the app was suspended; the system ended it (its
/// time limit or its update budget). The next file boundary finds it gone.
Future<void> theSystemStoppedUpdatingOrEndedTheActivity(
  WidgetTester tester,
) async {
  final world = liveActivityWorld;
  final item = world.s.item(
    'Twelve Files',
    totalMb: 100,
    bytesDone: 30000000,
    filesDone: 3,
  );
  world.focus = item;
  await world.setQueue([item], tester);
  world.bridge.backgrounded();
  world.platform.nextUpdate = LiveActivityUpdate.gone;
  await world.setQueue([world.s.moved(item, 40000000, filesDone: 4)], tester);
  expect(world.platform.showing, isFalse);
  expect(world.platform.count('start'), 1, reason: 'not in the background');
}
