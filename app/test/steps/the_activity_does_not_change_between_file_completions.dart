import 'package:flutter_test/flutter_test.dart';

import '../support/live_activity_harness.dart';

/// Usage: the activity does not change between file completions
///
/// More bytes of the next file arrive while the app is still suspended:
/// nothing is sent until that file completes.
Future<void> theActivityDoesNotChangeBetweenFileCompletions(
  WidgetTester tester,
) async {
  final world = liveActivityWorld;
  final item = world.s.controller.current.single;
  for (final done in [43000000, 46000000, 49000000]) {
    await world.setQueue([world.s.moved(item, done)], tester);
  }
  expect(world.platform.updates, hasLength(1));
}
