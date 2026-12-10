import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_availability_io.dart';
import 'package:test/test.dart';

/// Wraps a checker so a test can hold a batch until it says go.
final class _GatedChecker implements FileExistenceChecker {
  _GatedChecker(this.inner);

  final FileExistenceChecker inner;
  final Completer<void> reached = Completer<void>();
  final Completer<void> release = Completer<void>();
  int calls = 0;

  @override
  Future<ExistenceReport?> check(
    List<String> paths, {
    ImportCancelToken? cancelToken,
  }) async {
    calls++;
    if (!reached.isCompleted) reached.complete();
    await release.future;
    return inner.check(paths, cancelToken: cancelToken);
  }
}

final class _Env {
  _Env() {
    tmp = Directory.systemTemp.createTempSync('golpo_avail_');
    root = '${tmp.resolveSymbolicLinksSync()}/root';
    Directory(root).createSync();
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    resolver = StorageResolver(FixedStorageRoot(root));
  }

  late final Directory tmp;
  late final String root;
  late final LibraryDatabase db;
  late final DriftLibraryRepository repo;
  late final StorageResolver resolver;

  LibraryAvailability availability({
    FileExistenceChecker? scan,
    int batchFiles = 2000,
  }) => LibraryAvailability(
    repo,
    resolver,
    scanChecker: scan ?? const IsolateExistenceChecker(),
    bookChecker: const InProcessExistenceChecker(),
    batchFiles: batchFiles,
  );

  File fileOf(String bookId, String name) => File('$root/Books/$bookId/$name');

  /// A book of [parts] files, all written to disk.
  Future<String> book(String id, int parts, {bool write = true}) async {
    await repo.createBook(
      NewBook(
        id: id,
        title: id,
        files: [
          for (var i = 0; i < parts; i++)
            NewBookFile(relativePath: 'part${i + 1}.mp3', durationMs: 1000),
        ],
      ),
    );
    if (write) {
      for (var i = 0; i < parts; i++) {
        final f = fileOf(id, 'part${i + 1}.mp3')..createSync(recursive: true);
        f.writeAsBytesSync([1, 2, 3]);
      }
    }
    return id;
  }

  Future<void> dispose() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  }
}

void main() {
  late _Env env;
  late LibraryAvailability avail;

  setUp(() {
    env = _Env();
    avail = env.availability();
  });

  tearDown(() async {
    await avail.dispose();
    await env.dispose();
  });

  test('a book with every file is available', () async {
    await env.book('multi', 3);
    await env.book('single', 1);
    expect(await avail.scanAll(), ScanOutcome.completed);
    for (final id in ['multi', 'single']) {
      expect(avail.availabilityOf(id)!.status, AvailabilityStatus.available);
      expect(avail.availabilityOf(id)!.missingFileIndexes, isEmpty);
    }
  });

  test('deleting one file of a multi-file book flags it partial', () async {
    await env.book('multi', 3);
    env.fileOf('multi', 'part2.mp3').deleteSync();
    await avail.scanAll();
    final result = avail.availabilityOf('multi')!;
    expect(result.status, AvailabilityStatus.partial);
    expect(result.missingFileIndexes, [1]);
    expect(result.fileCount, 3);
  });

  test('deleting every file flags the book missing', () async {
    await env.book('multi', 2);
    for (final n in ['part1.mp3', 'part2.mp3']) {
      env.fileOf('multi', n).deleteSync();
    }
    await avail.scanAll();
    final result = avail.availabilityOf('multi')!;
    expect(result.status, AvailabilityStatus.missing);
    expect(result.missingFileIndexes, [0, 1]);
  });

  test('a single-file book with its file deleted is missing', () async {
    await env.book('single', 1);
    env.fileOf('single', 'part1.mp3').deleteSync();
    await avail.scanAll();
    expect(avail.availabilityOf('single')!.status, AvailabilityStatus.missing);
  });

  test('a directory in place of a file, a bad stored path and an empty '
      'file are judged like the player judges them', () async {
    await env.book('dir', 1, write: false);
    Directory('${env.root}/Books/dir/part1.mp3').createSync(recursive: true);
    await env.repo.createBook(
      const NewBook(
        id: 'bad',
        title: 'bad',
        files: [NewBookFile(relativePath: 'ok.mp3')],
      ),
    );
    await env.repo.createBook(
      const NewBook(
        id: 'empty',
        title: 'empty',
        files: [NewBookFile(relativePath: 'z.mp3')],
      ),
    );
    env.fileOf('empty', 'z.mp3')
      ..createSync(recursive: true)
      ..writeAsBytesSync(const []);
    await avail.scanAll();
    expect(avail.availabilityOf('dir')!.status, AvailabilityStatus.missing);
    expect(avail.availabilityOf('bad')!.status, AvailabilityStatus.missing);
    expect(avail.availabilityOf('empty')!.status, AvailabilityStatus.available);
  });

  test('a stored path that climbs out of the root counts as missing', () async {
    // Written below the repository's own validation.
    await env.repo.createBook(
      const NewBook(
        id: 'trav',
        title: 'trav',
        files: [NewBookFile(relativePath: 'ok.mp3')],
      ),
    );
    await env.db.customStatement(
      "UPDATE book_parts SET relative_path = '../../x.mp3' "
      "WHERE book_id = 'trav'",
    );
    await avail.scanAll();
    expect(avail.availabilityOf('trav')!.status, AvailabilityStatus.missing);
  });

  test('a restored file updates the status and notifies listeners', () async {
    await env.book('multi', 2);
    env.fileOf('multi', 'part1.mp3').deleteSync();
    await avail.scanAll();
    expect(avail.availabilityOf('multi')!.status, AvailabilityStatus.partial);

    final seen = expectLater(
      avail.watchBook('multi').map((a) => a?.status).take(2),
      emitsInOrder([AvailabilityStatus.partial, AvailabilityStatus.available]),
    );
    env.fileOf('multi', 'part1.mp3').writeAsBytesSync([9]);
    final after = await avail.checkBook('multi');
    expect(after!.status, AvailabilityStatus.available);
    await seen;
  });

  test('changes emits the whole map only when something changed', () async {
    await env.book('a', 1);
    final emitted = <Map<String, BookAvailability>>[];
    final sub = avail.changes.listen(emitted.add);
    await avail.scanAll();
    expect(emitted, hasLength(1));
    expect(emitted.single.keys, ['a']);
    await avail.scanAll();
    expect(emitted, hasLength(1));
    await sub.cancel();
  });

  test(
    'checkBook checks one book and returns null for an unknown id',
    () async {
      await env.book('multi', 2);
      env.fileOf('multi', 'part2.mp3').deleteSync();
      final result = await avail.checkBook('multi');
      expect(result!.status, AvailabilityStatus.partial);
      expect(await avail.checkBook('nope'), isNull);
    },
  );

  test('a large scan does its file checks in another isolate', () async {
    const books = 40;
    for (var i = 0; i < books; i++) {
      await env.book('b$i', 5);
    }
    env.fileOf('b7', 'part3.mp3').deleteSync();
    final workers = <String?>[];
    final checker = _Recording(const IsolateExistenceChecker(), workers.add);
    final scanning = env.availability(scan: checker, batchFiles: 50);
    expect(await scanning.scanAll(), ScanOutcome.completed);
    await scanning.dispose();
    expect(workers, hasLength(greaterThan(1)), reason: 'batched');
    expect(workers.toSet(), {availabilityIsolateName});
    expect(Isolate.current.debugName, isNot(availabilityIsolateName));
    expect(scanning.current, hasLength(books));
    expect(scanning.availabilityOf('b7')!.status, AvailabilityStatus.partial);
  });

  test('cancelling stops the scan and keeps batches already applied', () async {
    for (var i = 0; i < 6; i++) {
      await env.book('b$i', 2);
    }
    final gate = _GatedChecker(const InProcessExistenceChecker());
    final scanning = env.availability(scan: gate, batchFiles: 4);
    final token = ImportCancelToken();
    final outcome = scanning.scanAll(cancelToken: token);
    await gate.reached.future;
    token.cancel();
    gate.release.complete();
    expect(await outcome, ScanOutcome.cancelled);
    expect(gate.calls, 1);
    expect(scanning.current, isEmpty);
    await scanning.dispose();
  });

  test('cancelling kills the isolate worker', () async {
    for (var i = 0; i < 20; i++) {
      await env.book('b$i', 3);
    }
    final token = ImportCancelToken()..cancel();
    expect(
      await const IsolateExistenceChecker().check(['/x'], cancelToken: token),
      isNull,
    );
    final pending = ImportCancelToken();
    final run = const IsolateExistenceChecker().check([
      for (var i = 0; i < 20000; i++) '${env.root}/none/$i.mp3',
    ], cancelToken: pending);
    pending.cancel();
    expect(await run, isNull);
  });

  test('a newer scan replaces a running one', () async {
    await env.book('a', 1);
    final gate = _GatedChecker(const InProcessExistenceChecker());
    final first = env.availability(scan: gate);
    final firstRun = first.scanAll();
    await gate.reached.future;
    final secondRun = first.scanAll();
    gate.release.complete();
    expect(await firstRun, ScanOutcome.cancelled);
    expect(await secondRun, ScanOutcome.completed);
    expect(first.availabilityOf('a')!.isAvailable, isTrue);
    await first.dispose();
  });

  test('a book deleted during a scan leaves no result', () async {
    await env.book('gone', 2);
    await env.book('stay', 2);
    env.fileOf('gone', 'part1.mp3').deleteSync();
    final gate = _GatedChecker(const InProcessExistenceChecker());
    final scanning = env.availability(scan: gate);
    final run = scanning.scanAll();
    await gate.reached.future;
    await env.repo.delete('gone');
    gate.release.complete();
    expect(await run, ScanOutcome.completed);
    expect(scanning.availabilityOf('gone'), isNull);
    expect(scanning.availabilityOf('stay')!.isAvailable, isTrue);
    await scanning.dispose();
  });

  test('a book imported during a scan does not break it', () async {
    await env.book('old', 1);
    final gate = _GatedChecker(const InProcessExistenceChecker());
    final scanning = env.availability(scan: gate);
    final run = scanning.scanAll();
    await gate.reached.future;
    await env.book('fresh', 1);
    gate.release.complete();
    expect(await run, ScanOutcome.completed);
    expect(scanning.availabilityOf('old'), isNotNull);
    expect(scanning.availabilityOf('fresh'), isNull);
    expect((await scanning.checkBook('fresh'))!.isAvailable, isTrue);
    await scanning.dispose();
  });

  test('a book whose files were replaced during a scan is not stored '
      'with the old file list', () async {
    await env.book('swap', 1);
    final gate = _GatedChecker(const InProcessExistenceChecker());
    final scanning = env.availability(scan: gate);
    final run = scanning.scanAll();
    await gate.reached.future;
    await env.repo.replaceBookContent(
      'swap',
      contentHash: 'h',
      files: const [
        NewBookFile(relativePath: 'new1.mp3'),
        NewBookFile(relativePath: 'new2.mp3'),
      ],
      chapters: const [],
    );
    gate.release.complete();
    await run;
    expect(scanning.availabilityOf('swap'), isNull);
    expect(
      (await scanning.checkBook('swap'))!.status,
      AvailabilityStatus.missing,
    );
    await scanning.dispose();
  });

  test('a rescan drops results of books deleted earlier', () async {
    await env.book('a', 1);
    await avail.scanAll();
    await env.repo.delete('a');
    await avail.scanAll();
    expect(avail.current, isEmpty);
  });

  test('books inside folders are scanned too', () async {
    final folder = await env.repo.createFolder(title: 'F');
    await env.repo.createBook(
      NewBook(
        id: 'nested',
        title: 'nested',
        parentId: folder.id,
        files: const [NewBookFile(relativePath: 'a.mp3')],
      ),
    );
    await avail.scanAll();
    expect(avail.availabilityOf('nested')!.status, AvailabilityStatus.missing);
  });
}

final class _Recording implements FileExistenceChecker {
  _Recording(this.inner, this.onWorker);

  final FileExistenceChecker inner;
  final void Function(String?) onWorker;

  @override
  Future<ExistenceReport?> check(
    List<String> paths, {
    ImportCancelToken? cancelToken,
  }) async {
    final report = await inner.check(paths, cancelToken: cancelToken);
    if (report != null) onWorker(report.workerName);
    return report;
  }
}
