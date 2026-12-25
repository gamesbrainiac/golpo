import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';

import '../support/progress_notification_harness.dart';

/// Usage: the progress notification is shown and the app is in the background
Future<void> theProgressNotificationIsShownAndTheAppIsInTheBackground(
  WidgetTester tester,
) async {
  final world = progressNotificationWorld;
  final second = world.s.item('Emma', totalMb: 100, percent: 10);
  await world.titleAt(tester, queued: 1);
  // Two titles transfer at once (the manager runs up to 2).
  world.rest = [second, ...world.rest];
  await world.setQueue(tester, [world.focus!, ...world.rest]);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  addTearDown(
    () => tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    ),
  );
  expect(world.platform.shown.actionLabel, 'Pause');
}
