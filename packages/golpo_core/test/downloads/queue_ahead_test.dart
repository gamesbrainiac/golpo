@Timeout(Duration(seconds: 30))
library;

// What the manager hands to an engine that goes on without it, and when it
// takes it back (task 3.46, design D13). The engine is a fake that records
// the calls; the Android engine and its platform are tested in
// `app/test/platform/downloads/android_queue_ahead_test.dart`.

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/fake_transfer_engine.dart';
import '../support/import_test_file_systems.dart';

final class _AheadEngine implements QueueAheadEngine {
  final inner = FakeTransferEngine();

  /// Files held behind the running one, by entry id.
  final Map<String, List<TransferRequest>> ahead = {};

  /// Entries released while files were held, in order.
  final List<String> released = [];

  /// Entries with a file running or held: what would go on without the app.
  bool goesOn(String entryId) =>
      (ahead[entryId]?.isNotEmpty ?? false) ||
      inner.running.any((id) => id.startsWith('$entryId/'));

  @override
  Stream<TransferEvent> get events => inner.events;

  @override
  void handOver(List<TransferRequest> requests) =>
      ahead[requests.first.entryId] = requests;

  @override
  Future<void> release(String entryId) async {
    if (ahead.remove(entryId)?.isNotEmpty ?? false) released.add(entryId);
  }

  @override
  Future<void> start(TransferRequest request) {
    ahead[request.entryId]?.removeWhere((r) => r.id == request.id);
    return inner.start(request);
  }

  @override
  Future<void> pause(String id) async {
    ahead.remove(id.split('/').first);
    await inner.pause(id);
  }

  @override
  Future<void> cancel(String id) async {
    ahead.remove(id.split('/').first);
    await inner.cancel(id);
  }
}

void main() {
  late _AheadEngine engine;
  late DownloadManagerRig rig;

  setUp(() {
    engine = _AheadEngine();
    rig = DownloadManagerRig(transferEngine: engine, freeBytes: 1000000);
  });
  tearDown(() => rig.close());

  Future<void> complete(String title, int ordinal) async {
    engine.inner.complete(rig.transferOf(title, ordinal));
    await rig.settle();
  }

  /// Holds the verification of the file completed next open.
  Completer<FileStepResult> holdVerify() {
    final gate = Completer<FileStepResult>();
    (rig.finisher as StubFileFinisher).onVerify = (_, _) => gate.future;
    return gate;
  }

  Future<void> completeOnly(String title, int ordinal) async {
    engine.inner.complete(rig.transferOf(title, ordinal));
    // Not `settle`: the verification is held open.
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test('the files behind the started one are handed over, in order, each with '
      'its place in the title', () async {
    await rig.enqueue(
      'Dracula',
      descriptor: DownloadManagerRig.descriptor(sizes: [100, 200, 300]),
    );
    expect(engine.inner.started.single.ordinal, 0);
    expect(engine.inner.started.single.entryBytes, 600);
    final behind = engine.ahead[rig.idOf('Dracula')]!;
    expect([for (final r in behind) r.ordinal], [1, 2]);
    expect([for (final r in behind) r.bytesBefore], [100, 300]);
    expect([for (final r in behind) r.entryBytes], [600, 600]);
    expect(behind.first.url.path, '/book/1.mp3');
    expect(
      (await rig.store.files(rig.idOf('Dracula')))[1].state,
      DownloadFileState.pending,
      reason: 'the rows change only when the manager gets there',
    );
  });

  test('only active titles are handed over: two at most', () async {
    for (final t in ['A', 'B', 'C']) {
      await rig.enqueue(t, files: 3);
    }
    expect(engine.ahead.keys, [rig.idOf('A'), rig.idOf('B')]);
  });

  test('the title runs through and nothing is left with the engine', () async {
    await rig.enqueue('Dracula', files: 3);
    for (var i = 0; i < 3; i++) {
      await complete('Dracula', i);
    }
    expect(rig.audiobooks.requests, hasLength(1));
    expect(engine.goesOn(rig.idOf('Dracula')), isFalse);
    expect([for (final r in engine.inner.started) r.ordinal], [0, 1, 2]);
    expect(engine.released, isEmpty);
  });

  group('nothing goes on natively after', () {
    test('a pause during a transfer', () async {
      await rig.enqueue('Dracula', files: 3);
      await rig.pause('Dracula');
      expect(engine.goesOn(rig.idOf('Dracula')), isFalse);
    });

    test('a pause while a file is verified (no transfer of the manager '
        'runs)', () async {
      await rig.enqueue('Dracula', files: 3);
      final gate = holdVerify();
      await completeOnly('Dracula', 0);
      final id = rig.idOf('Dracula');
      expect(engine.ahead[id], isNotEmpty, reason: 'control');
      await rig.manager.pause(id);
      expect(engine.goesOn(id), isFalse);
      expect(engine.released, [id]);
      gate.complete(const FileStepPassed());
    });

    test('a cancel while a file is verified', () async {
      await rig.enqueue('Dracula', files: 3);
      final gate = holdVerify();
      await completeOnly('Dracula', 0);
      final id = rig.idOf('Dracula');
      await rig.manager.cancel(id);
      expect(engine.goesOn(id), isFalse);
      expect(await rig.store.find(id), isNull);
      gate.complete(const FileStepPassed());
    });

    test("the plugin's removal, for each of its titles", () async {
      await rig.enqueue('A', files: 3);
      await rig.enqueue('B', files: 3);
      final gate = holdVerify();
      await completeOnly('A', 0);
      await rig.manager.cancelAllFor(rigPluginId);
      expect(engine.goesOn(rig.idOf('A')), isFalse);
      expect(engine.goesOn(rig.idOf('B')), isFalse);
      gate.complete(const FileStepPassed());
    });

    test('Wi-Fi lost', () async {
      await rig.enqueue('Dracula', files: 3);
      rig.connectivity.kind = NetworkKind.cellular;
      await rig.settle();
      expect(engine.goesOn(rig.idOf('Dracula')), isFalse);
      rig.connectivity.kind = NetworkKind.wifi;
      await rig.settle();
      expect(engine.ahead[rig.idOf('Dracula')], hasLength(2));
    });

    test('too little space at the check before the next file', () async {
      await rig.enqueue('Dracula', files: 3);
      rig.freeSpace!.setQuietly(10);
      await complete('Dracula', 0);
      expect(
        (await rig.entryOf('Dracula')).stateReason,
        WaitingReason.storage.code,
      );
      expect(engine.goesOn(rig.idOf('Dracula')), isFalse);
    });

    test('a file that fails its verification for good', () async {
      await rig.enqueue('Dracula', files: 3);
      (rig.finisher as StubFileFinisher).onVerify = (_, _) =>
          const FileStepFailed('verify-failed');
      await complete('Dracula', 0);
      expect(await rig.titlesIn(DownloadEntryState.needsAttention), [
        'Dracula',
      ]);
      expect(engine.goesOn(rig.idOf('Dracula')), isFalse);
    });
  });

  test('a refused link: the rest is stopped before the plugin is asked, then '
      'handed over with the new links, and no attempt is counted', () async {
    await rig.enqueue('Dracula', files: 3);
    final id = rig.idOf('Dracula');
    var goingOn = true;
    rig.refreshSource
      ..answer(DownloadManagerRig.descriptor(slug: 'fresh', files: 3))
      ..onCall = (_) => goingOn = engine.goesOn(id);
    engine.inner.fail(
      rig.transferOf('Dracula', 0),
      TransferFailureKind.linkRejected,
    );
    await rig.settle();
    expect(goingOn, isFalse, reason: 'old links are never used meanwhile');
    expect(engine.inner.started.last.url.path, '/fresh/0.mp3');
    expect(
      [for (final r in engine.ahead[id]!) r.url.path],
      ['/fresh/1.mp3', '/fresh/2.mp3'],
    );
    expect((await rig.store.files(id)).first.attempts, 1);
  });

  group('after the app was not there', () {
    late MemoryImportFileSystem fs;

    setUp(() async {
      await rig.close();
      fs = MemoryImportFileSystem();
      engine = _AheadEngine();
      rig = DownloadManagerRig(transferEngine: engine, fileSystem: fs);
      await rig.enqueue('Dracula', files: 4);
      final id = rig.idOf('Dracula');
      rig.pluginDescriptors[id] = DownloadManagerRig.descriptor(files: 4);
      await rig.kill();
      engine.ahead.clear();
      await engine.inner.pause('$id/0'); // The process took it along.
      engine.inner.started.clear();
    });

    void finished(int ordinal, {int onDisk = 1000}) {
      final id = rig.idOf('Dracula');
      fs.addGeneratedFile('/downloads/$id/$ordinal.part', onDisk);
      rig.recovery.reports.add(RecoveredFinished(id, ordinal, bytes: 1000));
    }

    test('files that finished meanwhile are verified once and never asked for '
        'again; the next one is started', () async {
      finished(0);
      finished(1);
      finished(2);
      final report = await rig.launch();
      final id = rig.idOf('Dracula');
      expect(report.reconciled.adopted, ['$id/0', '$id/1', '$id/2']);
      expect((rig.finisher as StubFileFinisher).verified, [
        '$id/0',
        '$id/1',
        '$id/2',
      ]);
      expect([for (final r in engine.inner.started) r.ordinal], [3]);
      expect(rig.recovery.acknowledged, ['$id/0', '$id/1', '$id/2']);
    });

    test(
      'all finished: handed off without the plugin or the network',
      () async {
        for (var i = 0; i < 4; i++) {
          finished(i);
        }
        await rig.launch();
        expect(engine.inner.started, isEmpty);
        expect(rig.descriptorLookups, 0);
        expect(rig.audiobooks.requests, hasLength(1));
      },
    );

    test('a report without all its bytes is not believed', () async {
      finished(0);
      finished(1, onDisk: 999);
      await rig.launch();
      expect([for (final r in engine.inner.started) r.ordinal], [1]);
    });

    test('running the repair twice changes nothing more', () async {
      finished(0);
      finished(1);
      final id = rig.idOf('Dracula');
      await rig.reconciler.reconcile();
      final once = [for (final f in await rig.store.files(id)) f.state];
      rig.recovery.reports.add(RecoveredFinished(id, 1, bytes: 1000));
      final again = await rig.reconciler.reconcile();
      expect(again.adopted, isEmpty);
      expect([for (final f in await rig.store.files(id)) f.state], once);
    });
  });
}
