// Shared by the scenarios of task 3.41 (re-checking storage while the app
// runs): the real pipeline of the timer scenario.
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/manager_downloads_controller.dart';
import 'package:golpo/platform/storage/free_space.dart';
import 'package:golpo_core/golpo_core.dart';

import 'downloads_wiring_rig.dart';

/// The pipeline of the current scenario, or null.
WiringRig? storageRig;

/// Starts the pipeline with 100 bytes free and an entry that does not fit.
Future<void> startWaitingPipeline(WidgetTester tester) async {
  await tester.runAsync(() async {
    final rig = await WiringRig.start();
    storageRig = rig;
    addTearDown(() async {
      storageRig = null;
      await rig.close();
    });
    rig.freeSpace = FakeFreeSpaceProbe(100);
    await rig.launch();
    rig.offer('big', 'big.mp3', wiringAudio);
    await rig.acquire('big', 'Too Big');
    final waiting = await rig.entryIn('Too Big', DownloadEntryState.waiting);
    expect(waiting.entry.stateReason, WaitingReason.storage.code);
    await storageTimer(true);
  });
}

/// Waits (real time, bounded) until the storage timer is [running].
Future<void> storageTimer(bool running) async {
  final controller = storageRig!.controller as ManagerDownloadsController;
  for (var i = 0; i < 200 && controller.storageTimerRunning != running; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(controller.storageTimerRunning, running);
}
