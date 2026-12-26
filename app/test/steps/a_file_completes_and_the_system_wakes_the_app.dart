import 'package:flutter_test/flutter_test.dart';

import '../support/live_activity_harness.dart';

/// Usage: a file completes and the system wakes the app
///
/// Bytes of the file in flight arrive first (no change expected), then the
/// file completes.
Future<void> aFileCompletesAndTheSystemWakesTheApp(WidgetTester tester) async {
  final world = liveActivityWorld;
  final item = world.focus!;
  for (final done in [33000000, 36000000, 39000000]) {
    await world.setQueue([world.s.moved(item, done)], tester);
  }
  expect(world.platform.updates, isEmpty, reason: 'between file completions');
  await world.setQueue([world.s.moved(item, 40000000, filesDone: 4)], tester);
}
