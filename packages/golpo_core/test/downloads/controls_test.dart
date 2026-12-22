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

  Future<DownloadRecord> record(String title) async =>
      (await rig.store.find(rig.idOf(title)))!;

  group('pause and resume', () {
    test('pause keeps bytes and frees the slot; resume continues', () async {
      await rig.enqueue(
        'A',
        descriptor: DownloadManagerRig.descriptor(sizes: [1000]),
      );
      await rig.enqueue('B');
      await rig.enqueue('C');
      rig.engine.progress(rig.transferOf('A', 0), 400);
      await rig.settle();
      expect(await rig.manager.pause(rig.idOf('A')), isA<ControlDone>());
      await rig.settle();
      final a = await record('A');
      expect(a.entry.state, DownloadEntryState.paused);
      expect(a.files.single.bytesDone, 400);
      expect(rig.engine.paused, [rig.transferOf('A', 0)]);
      expect(await rig.titlesIn(DownloadEntryState.active), ['B', 'C']);

      await rig.manager.resume(rig.idOf('A'));
      await rig.settle();
      expect((await record('A')).entry.state, DownloadEntryState.queued);
      await rig.finishTitle('B');
      expect(rig.engine.started.last.entryId, rig.idOf('A'));
      expect(rig.engine.started.last.offset, 400);
    });

    test('double and wrong-state calls are refused or not found', () async {
      await rig.enqueue('A');
      final id = rig.idOf('A');
      expect(await rig.manager.pause(id), isA<ControlDone>());
      expect(await rig.manager.pause(id), isA<ControlRefused>());
      expect(await rig.manager.resume(id), isA<ControlDone>());
      expect(await rig.manager.resume(id), isA<ControlRefused>());
      expect(await rig.manager.retry(id), isA<ControlRefused>());
      expect(await rig.manager.pause('nope'), isA<ControlNotFound>());
      expect(await rig.manager.resume('nope'), isA<ControlNotFound>());
      expect(await rig.manager.retry('nope'), isA<ControlNotFound>());
      expect(await rig.manager.cancel('nope'), isA<ControlNotFound>());
    });

    test('a completion racing a pause ends in one persisted state', () async {
      await rig.enqueue('A', files: 2);
      final id = rig.idOf('A');
      rig.engine.complete(rig.transferOf('A', 0));
      final outcome = await rig.manager.pause(id);
      await rig.settle();
      expect(outcome, isA<ControlDone>());
      expect((await record('A')).entry.state, DownloadEntryState.paused);
      expect(rig.engine.running, isEmpty);
      // A late event from the stopped transfer changes nothing.
      final before = await rig.snapshot();
      rig.engine.complete(rig.transferOf('A', 0));
      await rig.settle();
      expect(await rig.snapshot(), before);
    });
  });

  group('cancel', () {
    test('asks first; declining changes nothing', () async {
      await rig.enqueue('A');
      rig.autoConfirmCancel = false;
      final before = await rig.snapshot();
      expect(await rig.manager.cancel(rig.idOf('A')), isA<ControlDeclined>());
      expect(rig.cancelPrompts, ['A']);
      expect(await rig.snapshot(), before);
      expect(rig.engine.cancelled, isEmpty);
      expect(rig.remover.directories, isEmpty);
    });

    test('deletes only after confirmation and frees the slot', () async {
      await rig.enqueue('A');
      await rig.enqueue('B');
      await rig.enqueue('C');
      rig.cancelAnswer = Completer<bool>();
      final id = rig.idOf('A');
      final done = rig.manager.cancel(id);
      await pumpEventQueue();
      expect(rig.remover.directories, isEmpty);
      expect(await rig.store.find(id), isNotNull);
      expect(await rig.manager.cancel(id), isA<ControlBusy>());
      rig.cancelAnswer!.complete(true);
      expect(await done, isA<ControlDone>());
      await rig.settle();
      expect(await rig.store.find(id), isNull);
      expect(await rig.store.files(id), isEmpty);
      expect(rig.engine.cancelled, [rig.transferOf('A', 0)]);
      expect(rig.remover.directories, ['/downloads/$id']);
      expect(await rig.titlesIn(DownloadEntryState.active), ['B', 'C']);
      expect(await rig.manager.cancel(id), isA<ControlNotFound>());
    });

    test('a finished entry is refused', () async {
      await rig.enqueue('A');
      await rig.finishTitle('A');
      expect(await rig.manager.cancel(rig.idOf('A')), isA<ControlRefused>());
    });

    test('a completion while asking leaves one consistent state', () async {
      await rig.enqueue('A');
      rig.cancelAnswer = Completer<bool>();
      final done = rig.manager.cancel(rig.idOf('A'));
      await pumpEventQueue();
      await rig.finishTitle('A');
      rig.cancelAnswer!.complete(true);
      expect(await done, isA<ControlRefused>());
      expect((await record('A')).entry.state, DownloadEntryState.finished);
    });
  });

  group('retry', () {
    test('restarts from the last verified file', () async {
      await rig.enqueue('A', files: 5);
      for (var i = 0; i < 3; i++) {
        await rig.completeFile('A', i);
      }
      rig.engine.fail(rig.transferOf('A', 3), TransferFailureKind.network);
      await rig.settle();
      expect(
        (await record('A')).entry.state,
        DownloadEntryState.needsAttention,
      );
      final startedBefore = rig.engine.started.length;
      expect(await rig.manager.retry(rig.idOf('A')), isA<ControlDone>());
      await rig.settle();
      final r = await record('A');
      expect(r.entry.state, DownloadEntryState.active);
      expect(r.entry.stateReason, isNull);
      expect(r.entry.attentionFix, isNull);
      expect(rig.engine.started.skip(startedBefore).map((q) => q.ordinal), [3]);
      expect(rig.remover.files, isEmpty);
    });

    test('a verify failure restarts that file from zero', () async {
      final finisher = rig.finisher as StubFileFinisher;
      finisher.onVerify = (_, _) => const FileStepFailed('verify-failed');
      await rig.enqueue('A', files: 2);
      await rig.completeFile('A', 0);
      expect(
        (await record('A')).entry.state,
        DownloadEntryState.needsAttention,
      );
      finisher.onVerify = null;
      expect(await rig.manager.retry(rig.idOf('A')), isA<ControlDone>());
      await rig.settle();
      final id = rig.idOf('A');
      expect(rig.remover.files, [
        '/downloads/$id/0.part',
        '/downloads/$id/staged/0.mp3',
      ]);
      expect(rig.engine.started.last.ordinal, 0);
      expect(rig.engine.started.last.offset, 0);
    });
  });
}
