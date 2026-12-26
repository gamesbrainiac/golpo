import 'package:flutter_test/flutter_test.dart';

import '../support/live_activity_harness.dart';

/// Usage: the app is opened again
Future<void> theAppIsOpenedAgain(WidgetTester tester) async {
  final world = liveActivityWorld;
  // More has transferred while the activity was gone.
  final item = world.s.controller.current.single;
  world.s.controller.set([world.s.moved(item, 60000000, filesDone: 6)]);
  await world.bridge.foregrounded();
  await world.settle(tester);
}
