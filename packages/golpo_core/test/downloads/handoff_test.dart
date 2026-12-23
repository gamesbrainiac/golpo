@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/fake_import_service.dart';
import '../support/import_test_file_systems.dart';

final _paths = DownloadPaths('/downloads');

/// Delegates to a handler a test can swap, as a new process gets a new one.
final class _Swappable implements HandoffHandler {
  _Swappable(this.inner);

  HandoffHandler inner;

  @override
  Future<void> handOff(HandoffRequest request) => inner.handOff(request);
}

final class _World {
  _World() {
    service = FakeImportService(mem);
    swap = _Swappable(_handler());
    rig = DownloadManagerRig(
      fileSystem: mem,
      keyVault: vault,
      audiobookHandler: swap,
    );
  }

  final mem = MemoryImportFileSystem();
  final vault = FakeDownloadKeyVault();
  final waits = <Duration>[];
  late final FakeImportService service;
  late final _Swappable swap;
  late final DownloadManagerRig rig;

  AudiobookHandoffHandler _handler() => AudiobookHandoffHandler(
    addCompletedDownload: service.add,
    delay: (d) async => waits.add(d),
  );

  /// A new process's handler over the same library.
  void restartHandler() => swap.inner = _handler();

  /// Enqueues [title] with [files] files, their staged copies in place and
  /// content keys in the vault, without completing any transfer.
  Future<DownloadEntry> enqueue(
    String title, {
    int files = 2,
    String pluginId = 'mock.store',
  }) async {
    await rig.enqueue(
      title,
      pluginId: pluginId,
      descriptor: DownloadManagerRig.descriptor(
        slug: title,
        files: files,
        encrypted: true,
      ),
    );
    final entry = await rig.entryOf(title);
    for (var i = 0; i < files; i++) {
      mem.addFile(_paths.stagedFile(entry.id, i, 'mp3'), [i, i, i]);
      vault.put(
        entry.id,
        i,
        FileKeyMaterial(
          scheme: ContentKeyScheme.aes256Ctr,
          key: List.filled(32, 7),
          iv: List.filled(16, 1),
        ),
      );
    }
    return entry;
  }

  List<String> get stagedLeft => mem.filesUnder('/downloads');

  Future<DownloadEntry> entry(String title) => rig.entryOf(title);
}

Future<_World> _world() async {
  final w = _World();
  addTearDown(w.rig.close);
  return w;
}

void main() {
  test(
    'success: one call with the enqueue id, key, files in order, source',
    () async {
      final w = await _world();
      final e = await w.enqueue('Dracula', files: 3);
      await w.rig.finishTitle('Dracula');

      expect(w.service.calls, hasLength(1));
      final call = w.service.calls.single;
      expect(call.bookId, e.bookId);
      expect(call.idempotencyKey, e.id);
      expect(call.files, [
        for (var i = 0; i < 3; i++) _paths.stagedFile(e.id, i, 'mp3'),
      ]);
      expect(call.sourceId, 'mock.store');
      expect(call.sourceUrl, 'golpo://plugin/mock.store/book/item-Dracula');
      expect(call.title, 'Dracula');
      final done = await w.entry('Dracula');
      expect(done.state, DownloadEntryState.finished);
      expect(done.finishedAt, isNotNull);
      expect(w.vault.holdsKeysOf(e.id), isFalse);
      expect(w.stagedLeft, isEmpty);
      expect(w.service.libraryFiles[e.bookId], hasLength(3));
    },
  );

  test(
    'source id and URL are on the library book and found by search',
    () async {
      final w = await _world();
      await w.enqueue('Dracula', pluginId: 'Mock Store');
      await w.rig.finishTitle('Dracula');
      final book = w.service.libraryBooks.single;
      expect(book.sourceId, 'Mock Store');
      final hit = LibraryDuplicateIndex.fromBooks(
        w.service.libraryBooks,
      ).match(pluginId: 'Mock Store', itemId: 'item-Dracula', title: 'Dracula');
      expect(hit?.kind, LibraryMatchKind.exact);
    },
  );

  test('keys are released only after the library confirmed', () async {
    final w = await _world();
    final e = await w.enqueue('Dracula');
    final gate = Completer<void>();
    w.service.gate = gate.future;
    await w.rig.completeFile('Dracula', 0);
    w.rig.engine.complete(w.rig.transferOf('Dracula', 1));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(w.service.calls, hasLength(1));
    expect(w.vault.holdsKeysOf(e.id), isTrue);
    expect((await w.entry('Dracula')).state, DownloadEntryState.active);
    expect(w.stagedLeft, hasLength(2));
    gate.complete();
    await w.rig.settle();
    expect(w.vault.holdsKeysOf(e.id), isFalse);
    expect((await w.entry('Dracula')).state, DownloadEntryState.finished);
    expect(w.stagedLeft, isEmpty);
  });

  test('calling the handler twice for one entry yields one book', () async {
    final w = await _world();
    final e = await w.enqueue('Dracula');
    await w.rig.finishTitle('Dracula');
    final request = HandoffRequest(
      entry: await w.entry('Dracula'),
      files: [
        for (var i = 0; i < 2; i++)
          HandoffFile(
            ordinal: i,
            path: _paths.stagedFile(e.id, i, 'mp3'),
            mimeType: 'audio/mpeg',
          ),
      ],
    );
    await w.swap.handOff(request);
    expect(w.service.books, hasLength(1));
    expect(w.service.libraryFiles[e.bookId], hasLength(2));
    expect(w.stagedLeft, isEmpty);
  });

  test('two calls at once share one library call', () async {
    final w = await _world();
    final e = await w.enqueue('Dracula');
    final gate = Completer<void>();
    w.service.gate = gate.future;
    final request = HandoffRequest(
      entry: e,
      files: [
        HandoffFile(
          ordinal: 0,
          path: _paths.stagedFile(e.id, 0, 'mp3'),
          mimeType: 'audio/mpeg',
        ),
      ],
    );
    final a = w.swap.handOff(request);
    final b = w.swap.handOff(request);
    gate.complete();
    await Future.wait([a, b]);
    expect(w.service.calls, hasLength(1));
  });

  test(
    'crash before confirmation: launch re-runs it, one book, no files',
    () async {
      final w = await _world();
      final e = await w.enqueue('Dracula');
      w.service.diesAfterCommit = Completer<void>().future;
      await w.rig.completeFile('Dracula', 0);
      w.rig.engine.complete(w.rig.transferOf('Dracula', 1));
      await w.service.committed.future;
      expect((await w.entry('Dracula')).state, DownloadEntryState.active);
      expect(w.vault.holdsKeysOf(e.id), isTrue);

      await w.rig.kill();
      w.service.diesAfterCommit = null;
      w.restartHandler();
      await w.rig.launch();

      expect(w.service.calls, hasLength(2));
      expect(w.service.calls.map((c) => c.idempotencyKey).toSet(), {e.id});
      expect(w.service.books, hasLength(1));
      expect(w.service.libraryFiles[e.bookId], hasLength(2));
      expect((await w.entry('Dracula')).state, DownloadEntryState.finished);
      expect(w.vault.holdsKeysOf(e.id), isFalse);
      expect(w.stagedLeft, isEmpty);
    },
  );

  test(
    'a position saved under the book id while downloading survives',
    () async {
      final w = await _world();
      final e = await w.enqueue('Dracula');
      // Positions live outside the library database until hand-off, by id.
      final positions = <String, int>{e.bookId: 42000};
      await w.rig.finishTitle('Dracula');
      expect(w.service.books.keys.single, e.bookId);
      expect(positions[e.bookId], 42000);
      expect(positions.keys, [w.service.libraryBooks.single.id]);
    },
  );

  test(
    'another key for the same book id is a conflict; nothing overwritten',
    () async {
      final w = await _world();
      final e = await w.enqueue('Dracula');
      // The library already holds the id under another key.
      w.service.books[e.bookId] = CompletedDownload(
        bookId: e.bookId,
        idempotencyKey: 'other',
        files: const ['/library/x.mp3'],
        sourceId: 'else',
        sourceUrl: 'golpo://plugin/else/book/1',
        title: 'Something else',
      );
      w.service.keys['other'] = e.bookId;
      await w.rig.finishTitle('Dracula');

      final r = await w.entry('Dracula');
      expect(r.state, DownloadEntryState.needsAttention);
      expect(r.stateReason, handoffConflictCode);
      expect(w.service.books[e.bookId]!.title, 'Something else');
      expect(w.service.calls, hasLength(1));
      expect(w.stagedLeft, hasLength(2));
      expect(w.vault.holdsKeysOf(e.id), isTrue);
    },
  );

  test(
    'transient failures are retried with backoff, then it succeeds',
    () async {
      final w = await _world();
      await w.enqueue('Dracula');
      w.service.script
        ..add(() => throw StateError('database is busy'))
        ..add(() => failedImport(ImportFailureKind.writeFailed));
      await w.rig.finishTitle('Dracula');

      expect(w.service.calls, hasLength(3));
      expect(w.waits, [const Duration(seconds: 2), const Duration(seconds: 4)]);
      expect((await w.entry('Dracula')).state, DownloadEntryState.finished);
      expect(w.service.books, hasLength(1));
      expect(
        w.rig.engine.started.length,
        2,
        reason: 'nothing downloaded again',
      );
    },
  );

  test('transient failures past the cap need attention, files kept', () async {
    final w = await _world();
    final e = await w.enqueue('Dracula');
    for (var i = 0; i <= DownloadLimits.maxTransferRetries; i++) {
      w.service.script.add(() => throw StateError('io'));
    }
    await w.rig.finishTitle('Dracula');

    expect(w.service.calls, hasLength(DownloadLimits.maxTransferRetries + 1));
    expect(w.waits, hasLength(DownloadLimits.maxTransferRetries));
    final r = await w.entry('Dracula');
    expect(r.state, DownloadEntryState.needsAttention);
    expect(r.stateReason, DownloadManager.handoffFailed);
    expect(r.attentionFix, DownloadManager.retryFix);
    expect(w.stagedLeft, hasLength(2));
    expect(w.vault.holdsKeysOf(e.id), isTrue);

    // Retry calls the entry point again and now it works.
    expect(await w.rig.manager.retry(e.id), isA<ControlDone>());
    await w.rig.settle();
    expect((await w.entry('Dracula')).state, DownloadEntryState.finished);
    expect(w.service.books, hasLength(1));
  });

  test(
    'permanent failures need attention at once with a code and fix',
    () async {
      final w = await _world();
      final e = await w.enqueue('Dracula');
      w.service.script.add(() => failedImport(ImportFailureKind.storageFull));
      await w.rig.finishTitle('Dracula');
      var r = await w.entry('Dracula');
      expect(r.state, DownloadEntryState.needsAttention);
      expect(r.stateReason, handoffStorageFullCode);
      expect(r.attentionFix, handoffStorageFullFix);
      expect(w.waits, isEmpty);
      expect(w.stagedLeft, hasLength(2));

      w.service.script.add(
        () => failedImport(ImportFailureKind.contentMismatch),
      );
      await w.rig.manager.retry(e.id);
      await w.rig.settle();
      r = await w.entry('Dracula');
      expect(r.stateReason, DownloadManager.handoffFailed);
      expect(r.attentionFix, DownloadManager.retryFix);
      expect(w.service.calls, hasLength(2));
      expect(w.stagedLeft, hasLength(2));
      expect(w.service.books, isEmpty);
    },
  );

  test('a library that skips a duplicate needs attention', () async {
    final w = await _world();
    await w.enqueue('Dracula');
    w.service.script.add(() => const CompletedDownloadSkipped(null));
    await w.rig.finishTitle('Dracula');
    final r = await w.entry('Dracula');
    expect(r.stateReason, handoffDuplicateCode);
    expect(w.stagedLeft, hasLength(2));
  });

  test('cancel during hand-off keeps the book and deletes nothing', () async {
    final w = await _world();
    final e = await w.enqueue('Dracula');
    final gate = Completer<void>();
    w.service.gate = gate.future;
    await w.rig.completeFile('Dracula', 0);
    w.rig.engine.complete(w.rig.transferOf('Dracula', 1));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    final outcome = await w.rig.manager.cancel(e.id);
    expect(outcome, isA<ControlAlreadyFinished>());
    expect(w.rig.cancelPrompts, isEmpty);
    expect(w.rig.remover.directories, isEmpty);
    expect(w.vault.deletedEntries.where((id) => id == e.id), isEmpty);

    gate.complete();
    await w.rig.settle();
    expect((await w.entry('Dracula')).state, DownloadEntryState.finished);
    expect(w.service.books.keys, [e.bookId]);
  });

  test('cancel-all for a plugin keeps an entry in the hand-over window and '
      'does not count it', () async {
    final w = await _world();
    final e = await w.enqueue('Dracula');
    await w.enqueue('Other');
    final gate = Completer<void>();
    w.service.gate = gate.future;
    await w.rig.completeFile('Dracula', 0);
    w.rig.engine.complete(w.rig.transferOf('Dracula', 1));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(await w.rig.manager.inProgressCountFor('mock.store'), 1);
    final r = await w.rig.manager.cancelAllFor('mock.store');
    expect((r.cancelled, r.kept), (1, 1));
    expect(w.vault.deletedEntries.where((id) => id == e.id), isEmpty);

    gate.complete();
    await w.rig.settle();
    expect((await w.entry('Dracula')).state, DownloadEntryState.finished);
    expect(w.service.books.keys, [e.bookId]);
  });

  test('pause during hand-off waits for it, then is refused', () async {
    final w = await _world();
    final e = await w.enqueue('Dracula');
    final gate = Completer<void>();
    w.service.gate = gate.future;
    await w.rig.completeFile('Dracula', 0);
    w.rig.engine.complete(w.rig.transferOf('Dracula', 1));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    var answered = false;
    final pausing = w.rig.manager.pause(e.id);
    unawaited(pausing.then((_) => answered = true));
    await Future<void>.delayed(Duration.zero);
    expect(answered, isFalse);
    gate.complete();
    expect(await pausing, isA<ControlRefused>());
    await w.rig.settle();
    expect((await w.entry('Dracula')).state, DownloadEntryState.finished);
    expect(w.service.books, hasLength(1));
  });
}
