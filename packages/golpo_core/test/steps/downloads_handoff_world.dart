/// What the hand-off scenarios (task 3.14) share: a download manager whose
/// audiobook handler is the real `AudiobookHandoffHandler` over a fake
/// import service, with the staged files in memory.
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/fake_import_service.dart';
import '../support/import_test_file_systems.dart';
import 'downloads_steps.dart' show downloadsRigKey;
import 'registry.dart';

const _key = 'downloads.handoff-world';
const _title = 'Dracula';
final _paths = DownloadPaths('/downloads');

/// A swappable handler: a new process gets a new one.
final class _Swappable implements HandoffHandler {
  _Swappable(this.inner);

  HandoffHandler inner;

  @override
  Future<void> handOff(HandoffRequest request) => inner.handOff(request);
}

final class HandoffWorld {
  HandoffWorld(this.ctx) {
    service = FakeImportService(mem);
    _swap = _Swappable(_handler());
    rig = DownloadManagerRig(
      fileSystem: mem,
      keyVault: FakeDownloadKeyVault(),
      audiobookHandler: _swap,
    );
  }

  final ScenarioContext ctx;
  final mem = MemoryImportFileSystem();
  late final FakeImportService service;
  late final _Swappable _swap;
  late final DownloadManagerRig rig;
  String pluginId = 'mock.store';
  int files = 2;

  /// Positions saved under a book id while downloading (they live outside
  /// the library database until hand-off).
  final Map<String, int> positions = {};

  AudiobookHandoffHandler _handler() => AudiobookHandoffHandler(
    addCompletedDownload: service.add,
    delay: (_) async {},
  );

  List<String> get stagedLeft => mem.filesUnder('/downloads');

  Future<DownloadEntry> entry() => rig.entryOf(_title);

  Future<void> enqueue() async {
    await rig.enqueue(_title, files: files, pluginId: pluginId);
    final e = await entry();
    for (var i = 0; i < files; i++) {
      mem.addFile(_paths.stagedFile(e.id, i, 'mp3'), [i, i, i]);
    }
  }
}

/// The scenario's world; the manager of the scenario (still empty) is
/// replaced by one with the real handler on first use.
Future<HandoffWorld> handoffWorld(ScenarioContext ctx) async {
  final existing = ctx[_key] as HandoffWorld?;
  if (existing != null) return existing;
  final old = ctx[downloadsRigKey] as DownloadManagerRig;
  expect(old.outcomes, isEmpty, reason: 'configure the manager first');
  await old.close();
  final world = HandoffWorld(ctx);
  ctx[_key] = world;
  ctx[downloadsRigKey] = world.rig;
  addTearDown(world.rig.close);
  return world;
}

HandoffWorld _of(ScenarioContext ctx) =>
    ctx[_key] as HandoffWorld? ?? (throw StateError('No fake import service'));

Future<void> fakeImportService(
  ScenarioContext ctx, {
  bool rejects = false,
}) async {
  final w = await handoffWorld(ctx);
  if (rejects) {
    w.service.script.add(() => failedImport(ImportFailureKind.contentMismatch));
  }
}

/// Enqueues the book and verifies its last file (every file completes).
Future<void> lastFileVerified(ScenarioContext ctx) async {
  final w = await handoffWorld(ctx);
  if (w.rig.outcomes.isEmpty) await w.enqueue();
  await w.rig.finishTitle(_title);
}

Future<void> handedOffFromPlugin(ScenarioContext ctx, String plugin) async {
  final w = await handoffWorld(ctx);
  w.pluginId = plugin;
  await lastFileVerified(ctx);
}

Future<void> expectBookInLibrary(ScenarioContext ctx) async =>
    expect(_of(ctx).service.libraryBooks, hasLength(1));

Future<void> expectSourceName(ScenarioContext ctx, String name) async =>
    expect(_of(ctx).service.libraryBooks.single.sourceId, name);

Future<void> expectSearchShowsInLibrary(ScenarioContext ctx) async {
  final w = _of(ctx);
  final e = await w.entry();
  final hit = LibraryDuplicateIndex.fromBooks(w.service.libraryBooks)
      .match(pluginId: e.pluginId, itemId: e.itemId, title: e.title);
  expect(hit?.kind, LibraryMatchKind.exact);
}

Future<void> expectCalledOnceWithSource(ScenarioContext ctx) async {
  final w = _of(ctx);
  final e = await w.entry();
  expect(w.service.calls, hasLength(1));
  final call = w.service.calls.single;
  expect(call.files, [
    for (var i = 0; i < w.files; i++) _paths.stagedFile(e.id, i, 'mp3'),
  ]);
  expect(call.bookId, e.bookId);
  expect(call.sourceId, e.pluginId);
  expect(call.sourceUrl, 'golpo://plugin/${e.pluginId}/book/${e.itemId}');
}

Future<void> expectFinished(ScenarioContext ctx) async =>
    expect((await _of(ctx).entry()).state, DownloadEntryState.finished);

Future<void> expectFilesKept(ScenarioContext ctx) async {
  final w = _of(ctx);
  expect(w.stagedLeft, hasLength(w.files));
  expect(w.service.books, isEmpty);
}

Future<void> retryCallsImportAgain(ScenarioContext ctx) async {
  final w = _of(ctx);
  final before = w.service.calls.length;
  final e = await w.entry();
  expect(await w.rig.manager.retry(e.id), isA<ControlDone>());
  await w.rig.settle();
  expect(w.service.calls.length, before + 1);
}

/// The process dies after the library committed and before it confirmed.
Future<void> restartBeforeConfirmation(ScenarioContext ctx) async {
  final w = await handoffWorld(ctx);
  await w.enqueue();
  w.service.diesAfterCommit = Completer<void>().future;
  final id = w.rig.idOf(_title);
  for (var i = 0; i < w.files; i++) {
    w.rig.engine.complete('$id/$i');
    // The last one starts a hand-off that never confirms: do not settle.
    if (i < w.files - 1) await w.rig.settle();
  }
  await w.service.committed.future;
  await w.rig.kill();
  w.service.diesAfterCommit = null;
  w._swap.inner = w._handler();
}

Future<void> expectHandoffRerunOnce(ScenarioContext ctx) async {
  final w = _of(ctx);
  expect(w.service.calls, hasLength(2));
  expect(w.service.calls.map((c) => c.idempotencyKey).toSet(), hasLength(1));
}

Future<void> expectOneCopy(ScenarioContext ctx) async {
  final w = _of(ctx);
  expect(w.service.books, hasLength(1));
  expect(w.service.libraryFiles.values.single, hasLength(w.files));
  expect(w.stagedLeft, isEmpty);
}

Future<void> expectFilesOnly(ScenarioContext ctx) async {
  final w = _of(ctx);
  expect(w.service.calls, hasLength(1));
  expect(w.service.calls.single.files, hasLength(w.files));
  // The request has no chapter field: the library reads them from the files.
  expect((await w.entry()).metadataJson, isNull);
}

Future<void> audiobookEnqueued(ScenarioContext ctx) async {
  final w = await handoffWorld(ctx);
  await w.enqueue();
}

Future<void> playedFromFirstFile(ScenarioContext ctx) async {
  final w = _of(ctx);
  await w.rig.completeFile(_title, 0);
}

Future<void> positionSavedWhileDownloading(ScenarioContext ctx) async {
  final w = _of(ctx);
  w.positions[(await w.entry()).bookId] = 42000;
}

Future<void> downloadHandedOff(ScenarioContext ctx) async {
  final w = _of(ctx);
  await w.rig.finishTitle(_title);
}

Future<void> expectBookIdFromEnqueue(ScenarioContext ctx) async {
  final w = _of(ctx);
  expect(w.service.books.keys.single, (await w.entry()).bookId);
}

Future<void> expectPositionKept(ScenarioContext ctx) async {
  final w = _of(ctx);
  final id = (await w.entry()).bookId;
  expect(w.service.libraryBooks.single.id, id);
  expect(w.positions[id], 42000);
}
