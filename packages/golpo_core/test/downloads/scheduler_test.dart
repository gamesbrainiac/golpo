@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';

/// A store that throws from `update` while [failUpdates] is set, to stand in
/// for a crash between two steps.
final class _CrashingStore implements DownloadStore {
  _CrashingStore(this._inner);

  final DownloadStore _inner;
  bool failUpdates = false;

  @override
  Future<DownloadRecord> enqueue({
    required String id,
    required DownloadKind kind,
    required String bookId,
    required String pluginId,
    required String itemId,
    required String title,
    required List<NewDownloadFile> files,
    String? targetBookId,
    String? author,
    String? encryptionScheme,
    String? metadataJson,
  }) => _inner.enqueue(
    id: id,
    kind: kind,
    bookId: bookId,
    pluginId: pluginId,
    itemId: itemId,
    title: title,
    files: files,
    targetBookId: targetBookId,
    author: author,
    encryptionScheme: encryptionScheme,
    metadataJson: metadataJson,
  );

  @override
  Future<DownloadEntry> createPreparing({
    required String id,
    required String bookId,
    required String pluginId,
    required String itemId,
    required String title,
    String? author,
    String? metadataJson,
    DateTime? at,
  }) => _inner.createPreparing(
    id: id,
    bookId: bookId,
    pluginId: pluginId,
    itemId: itemId,
    title: title,
    author: author,
    metadataJson: metadataJson,
    at: at,
  );

  @override
  Future<DownloadRecord> attachPreparing(
    String entryId, {
    required List<NewDownloadFile> files,
    String? encryptionScheme,
    String? metadataJson,
  }) => _inner.attachPreparing(
    entryId,
    files: files,
    encryptionScheme: encryptionScheme,
    metadataJson: metadataJson,
  );

  @override
  Future<DownloadRecord?> find(String id) => _inner.find(id);

  @override
  Future<DownloadRecord?> findByBook(String bookId) =>
      _inner.findByBook(bookId);

  @override
  Future<List<DownloadEntry>> findOpenByTitle(String pluginId, String itemId) =>
      _inner.findOpenByTitle(pluginId, itemId);

  @override
  Future<List<DownloadEntry>> queue({Set<DownloadEntryState>? states}) =>
      _inner.queue(states: states);

  @override
  Future<List<DownloadFileEntry>> files(String entryId) =>
      _inner.files(entryId);

  @override
  Future<DownloadRecord> update(
    String entryId, {
    DownloadEntryPatch? entry,
    List<DownloadFilePatch> files = const [],
  }) async {
    if (failUpdates) throw StateError('disk gone');
    return _inner.update(entryId, entry: entry, files: files);
  }

  @override
  Future<bool> delete(String entryId) => _inner.delete(entryId);
}

void main() {
  late DownloadManagerRig rig;

  setUp(() => rig = DownloadManagerRig());
  tearDown(() => rig.close());

  Future<DownloadRecord> recordOf(String title) async =>
      (await rig.store.find(rig.idOf(title)))!;

  Future<DownloadFileState> fileState(String title, int ordinal) async =>
      (await recordOf(title)).files[ordinal].state;

  group('enqueue', () {
    test('rejects every limit breach before storing anything', () async {
      final cases = [
        DownloadManagerRig.descriptor(files: 501, sizeBytes: 1),
        DownloadManagerRig.descriptor(sizes: [DownloadLimits.maxFileBytes + 1]),
        DownloadManagerRig.descriptor(
          sizes: List.filled(6, DownloadLimits.maxFileBytes),
        ),
      ];
      for (final (i, d) in cases.indexed) {
        final outcome = await rig.enqueue('T$i', descriptor: d);
        expect(outcome, isA<EnqueueRejected>());
        expect((outcome as EnqueueRejected).code, 'invalid-descriptor');
      }
      expect((rig.outcomes.cast<EnqueueRejected>()).map((o) => o.violation), [
        DownloadLimitViolation.tooManyFiles,
        DownloadLimitViolation.fileTooLarge,
        DownloadLimitViolation.totalTooLarge,
      ]);
      expect(await rig.store.queue(), isEmpty);
      expect(rig.engine.started, isEmpty);
    });

    test('stores the entry and every file before the first transfer', () async {
      DownloadRecord? seen;
      rig.engine.beforeStart = (r) async =>
          seen ??= await rig.store.find(r.entryId);
      await rig.enqueue('Dracula', files: 12);
      expect(seen, isNotNull);
      expect(seen!.files, hasLength(12));
      expect(seen!.files.first.state, DownloadFileState.transferring);
      expect(seen!.files.skip(1).map((f) => f.state).toSet(), {
        DownloadFileState.pending,
      });
      expect(seen!.entry.state, DownloadEntryState.active);
      expect(rig.engine.started.single.ordinal, 0);
    });

    test('assigns a book id and stores kind and scheme at enqueue', () async {
      final outcome = await rig.enqueue(
        'Carmilla',
        descriptor: DownloadManagerRig.descriptor(files: 2, encrypted: true),
      );
      final entry = (outcome as EnqueueAccepted).record.entry;
      expect(entry.state, DownloadEntryState.queued, reason: 'as stored');
      expect(entry.bookId, isNotEmpty);
      expect(entry.bookId, isNot(entry.id));
      expect(entry.kind, DownloadKind.audiobook);
      expect(entry.encryptionScheme, 'aes-256-ctr');
      expect((await rig.store.findByBook(entry.bookId))!.entry.id, entry.id);

      final text = await rig.enqueue('Notes', kind: DownloadKind.text);
      expect((text as EnqueueAccepted).record.entry.kind, DownloadKind.text);
    });

    test(
      'the transfer request carries the descriptor and the stored row',
      () async {
        await rig.enqueue('Emma', files: 2);
        final r = rig.engine.started.single;
        expect(r.url, Uri.https(rigFileHost, '/Emma/0.mp3'));
        expect(r.partFile, '/downloads/${rig.idOf('Emma')}/0.part');
        expect(r.expectedBytes, 1000);
        expect(r.offset, 0);
        expect((await recordOf('Emma')).files.first.attempts, 1);
      },
    );

    test('merges a title that is queued, active or paused', () async {
      await rig.enqueue('A');
      await rig.enqueue('B');
      await rig.enqueue('Dracula');
      expect(await rig.titlesIn(DownloadEntryState.queued), ['Dracula']);
      for (final title in ['Dracula', 'A']) {
        final again = await rig.enqueue('${title}2', itemId: 'item-$title');
        expect(again, isA<EnqueueMerged>());
        expect((again as EnqueueMerged).existing.id, rig.idOf(title));
        expect(again.userMessage, 'Already in downloads');
      }
      await rig.pause('B');
      expect(await rig.enqueue('B2', itemId: 'item-B'), isA<EnqueueMerged>());
      expect(await rig.store.queue(), hasLength(3));
    });

    test('two enqueues of one title at once make one entry', () async {
      final request = DownloadRequest(
        pluginId: rigPluginId,
        itemId: 'same',
        title: 'Same',
        descriptor: DownloadManagerRig.descriptor(),
      );
      final both = await Future.wait([
        rig.manager.enqueue(request),
        rig.manager.enqueue(request),
      ]);
      expect(both.first, isA<EnqueueAccepted>());
      expect(both.last, isA<EnqueueMerged>());
      expect(await rig.store.queue(), hasLength(1));
    });

    test('a finished title can be enqueued again', () async {
      await rig.enqueue('Done');
      await rig.finishTitle('Done');
      expect(await rig.titlesIn(DownloadEntryState.finished), ['Done']);
      final again = await rig.manager.enqueue(
        DownloadRequest(
          pluginId: rigPluginId,
          itemId: 'item-Done',
          title: 'Done',
          descriptor: DownloadManagerRig.descriptor(),
        ),
      );
      expect(again, isA<EnqueueAccepted>());
    });
  });

  group('scheduling', () {
    test('two titles are active, the rest queued in order', () async {
      for (final t in ['A', 'B', 'C', 'D', 'E']) {
        await rig.enqueue(t);
      }
      expect(await rig.titlesIn(DownloadEntryState.active), ['A', 'B']);
      expect(await rig.titlesIn(DownloadEntryState.queued), ['C', 'D', 'E']);
      expect(rig.engine.running, hasLength(2));
    });

    test('files of a title run one at a time, in order', () async {
      await rig.enqueue('Book', files: 3);
      expect(rig.engine.started.map((r) => r.ordinal), [0]);
      await rig.completeFile('Book', 0);
      expect(rig.engine.started.map((r) => r.ordinal), [0, 1]);
      expect(await fileState('Book', 0), DownloadFileState.complete);
      expect(await fileState('Book', 1), DownloadFileState.transferring);
      expect(await fileState('Book', 2), DownloadFileState.pending);
      final finisher = rig.finisher as StubFileFinisher;
      expect(finisher.verified, ['${rig.idOf('Book')}/0']);
    });

    test('a finished title frees its slot to the oldest queued one', () async {
      for (final t in ['A', 'B', 'C', 'D']) {
        await rig.enqueue(t, files: 2);
      }
      await rig.finishTitle('B');
      expect(await rig.titlesIn(DownloadEntryState.active), ['A', 'C']);
      final b = await recordOf('B');
      expect(b.entry.state, DownloadEntryState.finished);
      expect(b.entry.finishedAt, rig.clock.now());
      final handoff = rig.audiobooks.requests.single;
      expect(handoff.entry.bookId, b.entry.bookId);
      expect(handoff.files.map((f) => f.path), [
        '/downloads/${b.entry.id}/staged/0.mp3',
        '/downloads/${b.entry.id}/staged/1.mp3',
      ]);
      await rig.finishTitle('A');
      expect(rig.startOrder, ['A', 'B', 'C', 'D']);
    });

    test('a paused title holds no slot and keeps its bytes', () async {
      for (final t in ['A', 'B', 'C']) {
        await rig.enqueue(t);
      }
      rig.engine.progress(rig.transferOf('A', 0), 400);
      await rig.settle();
      expect(await rig.pause('A'), isTrue);
      expect(rig.engine.paused, [rig.transferOf('A', 0)]);
      expect(await rig.titlesIn(DownloadEntryState.active), ['B', 'C']);
      final a = await recordOf('A');
      expect(a.entry.state, DownloadEntryState.paused);
      expect(a.files.single.state, DownloadFileState.pending);
      expect(a.files.single.bytesDone, 400);
      // A queued title can be paused too and is then skipped.
      await rig.enqueue('D');
      expect(await rig.pause('D'), isTrue);
      await rig.finishTitle('B');
      expect(await rig.titlesIn(DownloadEntryState.active), ['C']);
      expect(await rig.pause('B'), isFalse, reason: 'finished');
    });

    test(
      'a failed transfer needs attention, frees the slot, no retry',
      () async {
        await rig.enqueue('A');
        await rig.enqueue('B');
        await rig.enqueue('C');
        rig.engine.fail(rig.transferOf('A', 0), TransferFailureKind.network);
        await rig.settle();
        final a = await recordOf('A');
        expect(a.entry.state, DownloadEntryState.needsAttention);
        expect(a.entry.stateReason, 'network');
        expect(a.entry.attentionFix, DownloadManager.retryFix);
        expect(a.files.single.state, DownloadFileState.failed);
        expect(a.files.single.errorCode, 'network');
        expect(await rig.titlesIn(DownloadEntryState.active), ['B', 'C']);
        expect(
          rig.engine.started.where((r) => r.entryId == a.entry.id),
          hasLength(1),
        );
      },
    );

    test('paused and waiting titles are not started', () async {
      // A title the network policy holds (SRD-311 releases a waiting entry
      // whose reason has cleared, so the hold must be a real one).
      rig.connectivity.kind = NetworkKind.cellular;
      await rig.networkSettings.setMode(rigPluginId, NetworkMode.anyNetwork);
      await rig.enqueue('A');
      await rig.enqueue('B');
      await rig.enqueue('Held', pluginId: 'wifi.only.plugin');
      await rig.finishTitle('A');
      expect(await rig.titlesIn(DownloadEntryState.active), ['B']);
      expect(await rig.titlesIn(DownloadEntryState.waiting), ['Held']);
    });
  });

  group('event ordering', () {
    test('a second completion or late events change nothing', () async {
      await rig.enqueue('A', files: 2);
      final id0 = rig.transferOf('A', 0);
      rig.engine
        ..complete(id0)
        ..emit(TransferCompleted(id0, bytes: 1000))
        ..progress(id0, 5)
        ..fail(id0, TransferFailureKind.server);
      await rig.settle();
      expect(rig.engine.started.map((r) => r.ordinal), [0, 1]);
      final a = await recordOf('A');
      expect(a.entry.state, DownloadEntryState.active);
      expect(a.files.map((f) => f.state), [
        DownloadFileState.complete,
        DownloadFileState.transferring,
      ]);
      expect(a.files.first.bytesDone, 1000);
    });

    test('an event for an unknown id is ignored', () async {
      await rig.enqueue('A');
      final before = await rig.snapshot();
      rig.engine
        ..complete('nope/0')
        ..fail('${rig.idOf('A')}/7', TransferFailureKind.unknown)
        ..emit(const TransferRestarted('x'));
      await rig.settle();
      expect(await rig.snapshot(), before);
    });

    test('events after a pause are ignored and no slot leaks', () async {
      await rig.enqueue('A');
      await rig.enqueue('B');
      await rig.enqueue('C');
      final id = rig.transferOf('A', 0);
      await rig.pause('A');
      rig.engine
        ..complete(id)
        ..fail(id, TransferFailureKind.network);
      await rig.settle();
      expect((await recordOf('A')).entry.state, DownloadEntryState.paused);
      expect(await rig.titlesIn(DownloadEntryState.active), ['B', 'C']);
      expect(rig.engine.running, hasLength(2));
    });

    test('an engine that completes from inside start', () async {
      rig.engine.beforeStart = (r) => rig.engine.complete(r.id);
      await rig.enqueue('A', files: 3);
      await rig.enqueue('B', files: 1);
      expect(
        [for (final r in rig.engine.started) r.id],
        unorderedEquals([
          rig.transferOf('A', 0),
          rig.transferOf('A', 1),
          rig.transferOf('A', 2),
          rig.transferOf('B', 0),
        ]),
      );
      expect(await rig.titlesIn(DownloadEntryState.finished), ['A', 'B']);
    });

    test('enqueue while the engine is still starting', () async {
      final gate = Completer<void>();
      rig.engine.beforeStart = (r) => gate.future;
      final first = rig.manager.enqueue(
        DownloadRequest(
          pluginId: rigPluginId,
          itemId: 'item-A',
          title: 'A',
          descriptor: DownloadManagerRig.descriptor(),
        ),
      );
      final later = [
        for (final t in ['B', 'C'])
          rig.manager.enqueue(
            DownloadRequest(
              pluginId: rigPluginId,
              itemId: 'item-$t',
              title: t,
              descriptor: DownloadManagerRig.descriptor(),
            ),
          ),
      ];
      await pumpEventQueue();
      expect(rig.engine.started, hasLength(1));
      gate.complete();
      for (final o in [await first, ...await Future.wait(later)]) {
        final e = (o as EnqueueAccepted).record.entry;
        rig.entryIds[e.title] = e.id;
      }
      await rig.settle();
      expect(await rig.titlesIn(DownloadEntryState.active), ['A', 'B']);
      expect(await rig.titlesIn(DownloadEntryState.queued), ['C']);
      expect(rig.engine.started, hasLength(2));
    });
  });

  group('progress', () {
    test('is written at most once per flush interval', () async {
      await rig.enqueue('A');
      final id = rig.transferOf('A', 0);
      Future<int> stored() async =>
          (await recordOf('A')).files.single.bytesDone;
      rig.engine.progress(id, 100);
      await rig.settle();
      expect(await stored(), 0);
      rig.clock.advance(DownloadLimits.progressFlushInterval);
      rig.engine.progress(id, 200);
      await rig.settle();
      expect(await stored(), 200);
      rig.engine.emit(TransferProgress(id, bytesDone: 300, etag: '"v1"'));
      await rig.settle();
      expect(await stored(), 300, reason: 'new validators are written at once');
      expect((await recordOf('A')).files.single.etag, '"v1"');
      rig.engine.emit(TransferRestarted(id));
      await rig.settle();
      expect(await stored(), 0);
      expect((await recordOf('A')).files.single.etag, isNull);
    });
  });

  group('seams', () {
    test('encrypted files go through decrypt before the next file', () async {
      await rig.enqueue(
        'A',
        descriptor: DownloadManagerRig.descriptor(files: 2, encrypted: true),
      );
      await rig.completeFile('A', 0);
      final finisher = rig.finisher as StubFileFinisher;
      expect(finisher.decrypted, ['${rig.idOf('A')}/0']);
      expect(await fileState('A', 0), DownloadFileState.complete);
      expect(rig.engine.started.map((r) => r.ordinal), [0, 1]);
    });

    test('a discarded file is transferred again; a failed one stops', () async {
      final finisher = rig.finisher as StubFileFinisher;
      var calls = 0;
      finisher.onVerify = (_, _) => ++calls == 1
          ? const FileStepDiscard()
          : const FileStepFailed('checksum-mismatch');
      await rig.enqueue('A');
      await rig.enqueue('B');
      await rig.enqueue('C');
      await rig.completeFile('A', 0);
      expect(
        rig.engine.started.where((r) => r.entryId == rig.idOf('A')),
        hasLength(2),
      );
      expect((await recordOf('A')).files.single.attempts, 2);
      await rig.completeFile('A', 0);
      final a = await recordOf('A');
      expect(a.entry.state, DownloadEntryState.needsAttention);
      expect(a.entry.stateReason, 'checksum-mismatch');
      expect(a.files.single.state, DownloadFileState.failed);
      expect(await rig.titlesIn(DownloadEntryState.active), ['B', 'C']);
    });

    test('a finisher that throws fails the file', () async {
      (rig.finisher as StubFileFinisher).onVerify = (_, _) =>
          throw StateError('boom');
      await rig.enqueue('A');
      await rig.completeFile('A', 0);
      expect((await recordOf('A')).entry.stateReason, 'verify-failed');
    });

    test('a refused hand-off needs attention and frees the slot', () async {
      rig.audiobooks.error = StateError('library refused');
      await rig.enqueue('A');
      await rig.enqueue('B');
      await rig.enqueue('C');
      await rig.finishTitle('A');
      final a = await recordOf('A');
      expect(a.entry.state, DownloadEntryState.needsAttention);
      expect(a.entry.stateReason, DownloadManager.handoffFailed);
      expect(a.files.single.state, DownloadFileState.complete);
      expect(await rig.titlesIn(DownloadEntryState.active), ['B', 'C']);
    });

    test('a pause during verification drops the late result', () async {
      final finisher = rig.finisher as StubFileFinisher;
      final gate = Completer<FileStepResult>();
      finisher.onVerify = (_, _) => gate.future;
      await rig.enqueue('A', files: 2);
      rig.engine.complete(rig.transferOf('A', 0));
      await pumpEventQueue();
      expect(await fileState('A', 0), DownloadFileState.verifying);
      // Not rig.pause: it settles, and the held verification never would.
      expect(await rig.manager.pause(rig.idOf('A')), isA<ControlDone>());
      gate.complete(const FileStepPassed());
      await rig.settle();
      expect(await fileState('A', 0), DownloadFileState.verifying);
      expect(rig.engine.started, hasLength(1));
    });
  });

  group('crash consistency', () {
    test('a failed write never reaches the engine', () async {
      late _CrashingStore crashing;
      await rig.close();
      rig = DownloadManagerRig(wrapStore: (s) => crashing = _CrashingStore(s));
      crashing.failUpdates = true;
      await expectLater(rig.enqueue('A', files: 2), throwsStateError);
      expect(rig.engine.started, isEmpty);
      final rows = await rig.store.queue();
      expect(rows.single.state, DownloadEntryState.queued);
      expect(
        (await rig.store.files(rows.single.id)).map((f) => f.state).toSet(),
        {DownloadFileState.pending},
      );
    });

    test(
      'without a descriptor after a restart the entry needs attention',
      () async {
        final db = rig.db;
        await rig.enqueue('A');
        await rig.enqueue('B');
        await rig.enqueue('Old');
        // A second manager over the same rows, with nothing in memory.
        final engine = rig.engine;
        final second = DownloadManager(
          store: rig.store,
          engine: engine,
          clock: rig.clock,
          paths: DownloadPaths('/downloads'),
          finisher: StubFileFinisher(),
          handoff: HandoffRegistry(),
          allowlistFor: (_) => DomainAllowlist.none,
          idGenerator: () => 'second',
        );
        addTearDown(second.dispose);
        await rig.store.update(
          rig.idOf('A'),
          entry: const DownloadEntryPatch(state: DownloadEntryState.paused),
        );
        await second.enqueue(
          DownloadRequest(
            pluginId: rigPluginId,
            itemId: 'item-New',
            title: 'New',
            descriptor: DownloadManagerRig.descriptor(),
          ),
        );
        await second.idle;
        final old = (await rig.store.find(rig.idOf('Old')))!;
        expect(old.entry.state, DownloadEntryState.needsAttention);
        expect(old.entry.stateReason, DownloadManager.descriptorUnavailable);
        expect(await db.select(db.downloads).get(), hasLength(4));
      },
    );

    test(
      'a descriptor lookup lets an entry start without one in memory',
      () async {
        final looked = <String>[];
        await rig.close();
        rig = DownloadManagerRig(
          descriptorLookup: (e) async {
            looked.add(e.title);
            return DownloadManagerRig.descriptor(slug: 'fresh');
          },
        );
        await rig.store.enqueue(
          id: 'pre',
          kind: DownloadKind.audiobook,
          bookId: 'book-pre',
          pluginId: rigPluginId,
          itemId: 'pre',
          title: 'Pre',
          files: const [
            NewDownloadFile(sizeBytes: 1000, mimeType: 'audio/mpeg'),
          ],
        );
        await rig.enqueue('Now');
        expect(looked, ['Pre']);
        expect(rig.engine.started.first.url.path, '/fresh/0.mp3');
      },
    );
  });
}
