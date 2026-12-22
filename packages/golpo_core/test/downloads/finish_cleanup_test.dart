// A finished download leaves nothing behind (task SRD-340, item 2): after
// the library commit, the commit callback (the player switching sources) and
// the library's deletion of the staged files, the entry is marked finished
// and its folder is removed at once. A death between any two steps is
// repaired by the next launch. Real files in a temp directory.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';

/// The library of this test: a book is "committed" by writing its marker;
/// the staged files are deleted after the commit callback. [dieAfter] makes
/// the call never return after the named step (a killed process).
final class _Library {
  _Library(this.dir, this.log);

  final Directory dir;
  final List<String> log;
  String? dieAfter;

  bool committed(String key) => File('${dir.path}/$key.committed').existsSync();

  Future<CompletedDownloadResult> add(CompletedDownload d) async {
    Future<void> step(String name) async {
      log.add(name);
      if (dieAfter == name) await Completer<void>().future;
    }

    if (!committed(d.idempotencyKey)) {
      File('${dir.path}/${d.idempotencyKey}.committed').writeAsStringSync('x');
      await step('commit');
    }
    await d.onCommitted?.call();
    await step('switched');
    for (final f in d.files) {
      final file = File(f);
      if (file.existsSync()) file.deleteSync();
    }
    await step('staged-deleted');
    return CompletedDownloadAdded(
      book: LibraryBook(
        id: d.bookId,
        parentId: null,
        sortOrder: 0,
        title: 't',
        addedAt: DateTime.utc(2026),
      ),
    );
  }
}

void main() {
  late Directory tmp;
  late Directory libraryDir;
  late String root;
  late DownloadPaths paths;
  late List<String> log;
  late _Library library;
  late DownloadManagerRig rig;
  late _SwappableHandler handler;

  AudiobookHandoffHandler newHandler() => AudiobookHandoffHandler(
    addCompletedDownload: library.add,
    delay: (_) async {},
    onLibraryCommitted: (_) async => log.add('callback'),
  );

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('golpo_finish_cleanup_');
    libraryDir = Directory('${tmp.path}/library')..createSync();
    root = '${tmp.path}/downloads';
    paths = DownloadPaths(root);
    log = [];
    library = _Library(libraryDir, log);
    handler = _SwappableHandler(newHandler());
    final finisher = StubFileFinisher()
      ..onVerify = (entry, file) {
        final path = paths.stagedFileOf(entry, file)!;
        File(path)
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync([1, 2, 3]);
        return const FileStepPassed();
      };
    rig = DownloadManagerRig(
      finisher: finisher,
      downloadsRoot: root,
      fileSystem: const IoImportFileSystem(),
      audiobookHandler: handler,
    );
  });

  tearDown(() async {
    await rig.close();
    tmp.deleteSync(recursive: true);
  });

  Future<String> download() async {
    await rig.enqueue(
      'Book',
      descriptor: DownloadManagerRig.descriptor(slug: 'Book', files: 2),
    );
    await rig.completeFile('Book', 0);
    rig.engine.complete(rig.transferOf('Book', 1));
    return rig.idOf('Book');
  }

  Future<DownloadEntryState> stateOf(String id) async =>
      (await rig.store.find(id))!.entry.state;

  test('order: library commit, player switched, staged deleted, then '
      'finished, then the folder is gone', () async {
    final states = <String>[];
    handler.after = () async {
      // The library call has returned; the entry is not finished yet and
      // the staged files are already gone.
      states.add((await stateOf(rig.idOf('Book'))).name);
      states.add(
        Directory('$root/${rig.idOf('Book')}/staged').listSync().isEmpty
            ? 'staged-empty'
            : 'staged-left',
      );
    };
    final id = await download();
    await rig.settle();

    expect(log, ['commit', 'callback', 'switched', 'staged-deleted']);
    expect(states, ['active', 'staged-empty']);
    expect(await stateOf(id), DownloadEntryState.finished);
    expect(Directory('$root/$id').existsSync(), isFalse);
    expect(Directory(root).listSync(), isEmpty);
  });

  for (final dieAfter in ['commit', 'switched', 'staged-deleted']) {
    test('a death after "$dieAfter" is repaired at the next launch', () async {
      library.dieAfter = dieAfter;
      final id = await download();
      // The process dies inside the library call.
      await pumpEventQueue(times: 100);
      expect(await stateOf(id), DownloadEntryState.active);
      await rig.kill();

      library.dieAfter = null;
      handler.inner = newHandler();
      log.clear();
      await rig.launch();

      expect(await stateOf(id), DownloadEntryState.finished);
      expect(Directory('$root/$id').existsSync(), isFalse);
      expect(
        libraryDir.listSync().length,
        1,
        reason: 'one book, however often the hand-off ran',
      );
      // The callback runs again after a repeat: the player may not have
      // switched before the death.
      expect(log, contains('callback'));
    });
  }

  test('a death after finished, before the folder goes: the sweep removes '
      'it at the next launch', () async {
    final remover = _FailingRemover();
    final failing = DownloadManagerRig(
      finisher: StubFileFinisher()
        ..onVerify = (entry, file) {
          File(paths.stagedFileOf(entry, file)!)
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync([1]);
          return const FileStepPassed();
        },
      downloadsRoot: '${tmp.path}/other',
      fileRemover: remover,
      audiobookHandler: AudiobookHandoffHandler(
        addCompletedDownload: library.add,
        delay: (_) async {},
      ),
    );
    addTearDown(failing.close);
    await failing.enqueue('Book');
    await failing.completeFile('Book', 0);
    final id = failing.idOf('Book');
    final other = DownloadPaths('${tmp.path}/other');
    expect(
      (await failing.store.find(id))!.entry.state,
      DownloadEntryState.finished,
    );
    expect(remover.directoryAttempts, [other.entryDirectory(id)]);
    // The sweep treats a finished entry's whole folder as removable.
    const fs = IoImportFileSystem();
    Directory(other.entryDirectory(id)).createSync(recursive: true);
    final swept = await DownloadCleanup(fs, other).sweep([
      SweepEntry(id: id, fileCount: 1, isActive: false, isFinished: true),
    ], isBusy: (_) => false);
    expect(swept.removed, [other.entryDirectory(id)]);
    expect(Directory(other.entryDirectory(id)).existsSync(), isFalse);
  });
}

final class _SwappableHandler implements HandoffHandler {
  _SwappableHandler(this.inner);

  HandoffHandler inner;

  /// Runs after the inner handler returned, before the manager goes on.
  Future<void> Function()? after;

  @override
  Future<void> handOff(HandoffRequest request) async {
    await inner.handOff(request);
    await after?.call();
  }
}

final class _FailingRemover implements DownloadFileRemover {
  final List<String> directoryAttempts = [];

  @override
  Future<void> deleteFile(String path) async {}

  @override
  Future<void> deleteDirectory(String path) async {
    directoryAttempts.add(path);
    throw const FileSystemException('busy');
  }
}
