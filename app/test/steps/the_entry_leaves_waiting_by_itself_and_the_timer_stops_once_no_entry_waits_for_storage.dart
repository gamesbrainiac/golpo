import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/storage_recheck_world.dart';

/// Usage: the entry leaves waiting by itself, and the timer stops once no entry waits for storage
Future<void>
theEntryLeavesWaitingByItselfAndTheTimerStopsOnceNoEntryWaitsForStorage(
  WidgetTester tester,
) async {
  final rig = storageRig!;
  await tester.runAsync(() async {
    await storageTimer(false);
    // The footer's figure followed the freed space.
    final footer = await rig.controller.storage.first;
    expect(footer.freeBytes, 50 * 1000 * 1000 * 1000);
  });
  expect(rig.clock.repeating, isEmpty);
}
