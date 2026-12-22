@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';

void main() {
  late DownloadManagerRig rig;
  setUp(() => rig = DownloadManagerRig());
  tearDown(() => rig.close());

  /// The hand-off is held open, so the manager never goes idle.
  Future<void> finishWithoutSettling() async {
    rig.engine.complete(rig.transferOf('A', 0));
    await pumpEventQueue();
  }

  Future<void> reachHandoff() async {
    rig.audiobooks.hold = Completer<void>();
    await rig.enqueue('A');
    await finishWithoutSettling();
    expect(rig.audiobooks.requests, hasLength(1));
  }

  test('cancel while the book is handed over leaves it and says so', () async {
    await reachHandoff();
    final out = await rig.manager.cancel(rig.idOf('A'));
    expect(out, isA<ControlAlreadyFinished>());
    expect(rig.cancelPrompts, isEmpty, reason: 'not even asked');
    expect(rig.remover.directories, isEmpty);
    rig.audiobooks.hold!.complete();
    await rig.settle();
    expect((await rig.entryOf('A')).state.name, 'finished');
  });

  test(
    'the hand-off starting while the user is asked still keeps it',
    () async {
      rig.audiobooks.hold = Completer<void>();
      await rig.enqueue('A');
      rig.cancelAnswer = Completer<bool>();
      final done = rig.manager.cancel(rig.idOf('A'));
      await pumpEventQueue();
      await finishWithoutSettling();
      rig.cancelAnswer!.complete(true);
      expect(await done, isA<ControlAlreadyFinished>());
      expect(rig.remover.directories, isEmpty);
      rig.audiobooks.hold!.complete();
      await rig.settle();
      expect((await rig.entryOf('A')).state.name, 'finished');
    },
  );

  test('the user sentence', () {
    expect(
      const ControlAlreadyFinished().userMessage,
      'This download had already finished. The book stays in your library.',
    );
  });
}
