import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../support/import_test_file_systems.dart';

/// Reads a duration from the file size (one second per byte) unless a test
/// sets [durationOverride], and answers a title from the file name's stem. The copy
/// of a replace has a numbered name, so the stem is cut at " (".
final class _SizeReader implements MetadataReader {
  Duration? durationOverride;
  String? author;

  @override
  Future<AudioMetadata> read(String absolutePath, {AudioFormat? format}) async {
    final length = File(absolutePath).lengthSync();
    final name = absolutePath.substring(absolutePath.lastIndexOf('/') + 1);
    var stem = name.substring(0, name.lastIndexOf('.'));
    final paren = stem.indexOf(' (');
    if (paren > 0) stem = stem.substring(0, paren);
    return AudioMetadata(
      format: AudioFormat.mp3,
      duration: durationOverride ?? Duration(seconds: length),
      title: stem,
      author: author,
      chapters: [
        EmbeddedChapter(
          title: 'Chapter 1',
          start: Duration.zero,
          end: durationOverride ?? Duration(seconds: length),
        ),
      ],
    );
  }
}

/// Answers from a script and records what it was asked.
final class _Script implements DuplicateResolver {
  _Script(this.decisions);

  final List<DuplicateDecision> decisions;
  final List<DuplicateInfo> asked = [];
  Future<DuplicateDecision> Function(DuplicateInfo info)? custom;

  @override
  Future<DuplicateDecision> resolve(DuplicateInfo info) {
    asked.add(info);
    final c = custom;
    if (c != null) return c(info);
    return Future.value(decisions[(asked.length - 1) % decisions.length]);
  }
}

const _skip = DuplicateDecision(DuplicateChoice.skip);
const _keep = DuplicateDecision(DuplicateChoice.keepBoth);
const _replace = DuplicateDecision(DuplicateChoice.replace);

final class _Env {
  _Env() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tmp = Directory.systemTemp.createTempSync('golpo_dup_');
    final real = tmp.resolveSymbolicLinksSync();
    root = Directory('$real/root')..createSync();
    sources = Directory('$real/src')..createSync();
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    store = DriftProgressStore(db);
  }

  late final Directory tmp;
  late final Directory root;
  late final Directory sources;
  late final LibraryDatabase db;
  late DriftLibraryRepository repo;
  late final DriftProgressStore store;
  final reader = _SizeReader();

  String get books => '${root.path}/Books';

  ImportPipeline pipeline({
    DuplicateResolver? resolver,
    ImportFileSystem? fs,
    int fullHashChunkSize = 4096,
  }) {
    final fileSystem = fs ?? const IoImportFileSystem();
    return ImportPipeline(
      repository: repo,
      metadataReader: reader,
      storageRoot: FixedStorageRoot(root.path),
      fileSystem: fileSystem,
      copyEngine: InProcessCopyEngine(fileSystem),
      chunkSize: 1024,
      progressInterval: Duration.zero,
      duplicateResolver: resolver,
      fullHashChunkSize: fullHashChunkSize,
    );
  }

  /// Writes [length] pattern bytes (varied by [seed]) as a source file.
  String file(String name, int length, {int seed = 0, String dir = ''}) {
    final folder = Directory('${sources.path}/$dir')
      ..createSync(recursive: true);
    final bytes = Uint8List(length);
    for (var i = 0; i < length; i++) {
      bytes[i] = (i * 31 + 7 + seed) & 0xff;
    }
    return (File('${folder.path}/$name')..writeAsBytesSync(bytes)).path;
  }

  ImportRequest one(String path, {String? parentId}) =>
      ImportRequest(sourcePaths: [path], parentId: parentId);

  /// Entries of the directory of book [id].
  List<String> dirOf(String id) {
    final dir = Directory('$books/$id');
    if (!dir.existsSync()) return const [];
    return [
      for (final e in dir.listSync()) e.path.substring(dir.path.length + 1),
    ]..sort();
  }

  /// Every file under the books directory, relative.
  List<String> tree() {
    final dir = Directory(books);
    if (!dir.existsSync()) return const [];
    return [
      for (final e in dir.listSync(recursive: true))
        if (e is File) e.path.substring(books.length + 1),
    ]..sort();
  }

  Future<ImportSucceeded> importOne(String path, {String? parentId}) async {
    final outcome = await pipeline().import(one(path, parentId: parentId));
    return outcome as ImportSucceeded;
  }

  Future<void> dispose() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  }
}

void main() {
  late _Env env;
  setUp(() => env = _Env());
  tearDown(() => env.dispose());

  ImportBatch batchOf(_Script resolver, {ImportFileSystem? fs}) =>
      ImportBatch(env.pipeline(resolver: resolver, fs: fs));

  group('detection', () {
    test('without a resolver every import adds a book', () async {
      final path = env.file('story.mp3', 800);
      await env.importOne(path);
      final again = await env.pipeline().import(env.one(path));
      expect(again, isA<ImportSucceeded>());
      expect(await env.repo.listChildren(null), hasLength(2));
    });

    test('the identical file is a duplicate and the user is asked', () async {
      final path = env.file('story.mp3', 800);
      final first = await env.importOne(path);
      final script = _Script([_skip]);
      final outcome = await env
          .pipeline(resolver: script)
          .import(env.one(path));
      expect(outcome, isA<ImportSkipped>());
      expect(script.asked, hasLength(1));
      expect(script.asked.single.existing.id, first.book.id);
      expect(script.asked.single.incomingFileNames, ['story.mp3']);
      expect(script.asked.single.incomingTitle, 'story');
    });

    test('a new file is not a duplicate and is not asked about', () async {
      await env.importOne(env.file('a.mp3', 800));
      final script = _Script([_skip]);
      final outcome = await env
          .pipeline(resolver: script)
          .import(env.one(env.file('b.mp3', 900)));
      expect(outcome, isA<ImportSucceeded>());
      expect(script.asked, isEmpty);
    });

    test(
      'same title and author with different content is not a duplicate',
      () async {
        env.reader.author = 'Same Author';
        await env.importOne(env.file('story.mp3', 800, dir: 'a'));
        final script = _Script([_skip]);
        final outcome = await env
            .pipeline(resolver: script)
            .import(env.one(env.file('story.mp3', 800, seed: 5, dir: 'b')));
        expect(outcome, isA<ImportSucceeded>());
        expect(script.asked, isEmpty);
        expect(await env.repo.listChildren(null), hasLength(2));
      },
    );

    test(
      'a fast-hash collision that is not a real duplicate imports',
      () async {
        // Same size, same first and last 64 KiB, different middle.
        const size = 3 * contentHashWindow;
        final a = env.file('big.mp3', size, dir: 'a');
        final b = env.file('big.mp3', size, dir: 'b');
        final bytes = File(b).readAsBytesSync();
        bytes[size ~/ 2] ^= 0xff;
        File(b).writeAsBytesSync(bytes);
        const fs = IoImportFileSystem();
        expect(
          await partialContentHash(fs, a, size),
          await partialContentHash(fs, b, size),
          reason: 'the fast hashes collide',
        );
        expect(
          await fullContentHash(fs, a, size),
          isNot(await fullContentHash(fs, b, size)),
        );

        await env.importOne(a);
        final script = _Script([_skip]);
        final outcome = await env.pipeline(resolver: script).import(env.one(b));
        expect(outcome, isA<ImportSucceeded>());
        expect(script.asked, isEmpty);
        expect(await env.repo.listChildren(null), hasLength(2));
      },
    );

    test(
      'the same large file is confirmed as a duplicate by the full hash',
      () async {
        final path = env.file('big.mp3', 3 * contentHashWindow);
        await env.importOne(path);
        final script = _Script([_skip]);
        final outcome = await env
            .pipeline(resolver: script)
            .import(env.one(path));
        expect(outcome, isA<ImportSkipped>());
      },
    );

    test(
      'a missing stored file means no duplicate and the import proceeds',
      () async {
        final path = env.file('story.mp3', 800);
        final first = await env.importOne(path);
        File('${env.books}/${first.book.id}/story.mp3').deleteSync();
        final script = _Script([_skip]);
        final outcome = await env
            .pipeline(resolver: script)
            .import(env.one(path));
        expect(outcome, isA<ImportSucceeded>());
        expect(script.asked, isEmpty);
        expect(await env.repo.listChildren(null), hasLength(2));
      },
    );

    test('multi-file books: all parts equal in order is a duplicate', () async {
      final parts = [env.file('p1.mp3', 800), env.file('p2.mp3', 700)];
      final request = ImportRequest(sourcePaths: parts, title: 'Two parts');
      final first = await env.pipeline().import(request);
      expect(first, isA<ImportSucceeded>());

      final script = _Script([_skip]);
      final outcome = await env.pipeline(resolver: script).import(request);
      expect(outcome, isA<ImportSkipped>());
      expect(script.asked.single.incomingFileNames, ['p1.mp3', 'p2.mp3']);
      expect(script.asked.single.incomingTitle, 'Two parts');

      // One part with other bytes: a different book.
      final other = ImportRequest(
        sourcePaths: [
          parts[0],
          env.file('p2.mp3', 700, seed: 3, dir: 'x'),
        ],
      );
      expect(
        await env.pipeline(resolver: script).import(other),
        isA<ImportSucceeded>(),
      );
      // The same parts in another order: a different book.
      final reversed = ImportRequest(sourcePaths: parts.reversed.toList());
      expect(
        await env.pipeline(resolver: script).import(reversed),
        isA<ImportSucceeded>(),
      );
      expect(script.asked, hasLength(1));
    });
  });

  group('skip', () {
    test('adds nothing, copies nothing, leaves progress alone', () async {
      final path = env.file('story.mp3', 800);
      final first = await env.importOne(path);
      await env.store.setPosition(first.book.id, 600000);
      await env.store.flush();
      final before = env.tree();

      final summary = await batchOf(_Script([_skip])).run([env.one(path)]);

      expect(summary.imported, isEmpty);
      expect(summary.skipped, [
        const SkippedItem(
          fileName: 'story.mp3',
          reason: 'duplicate of "story"',
          requestIndex: 0,
          existingTitle: 'story',
        ),
      ]);
      expect(summary.announcement, '0 books imported, 1 duplicate skipped');
      expect(env.tree(), before);
      expect(await env.repo.listChildren(null), hasLength(1));
      expect((await env.store.getProgress(first.book.id))!.positionMs, 600000);
    });
  });

  group('keep both', () {
    test('imports a second book with a numbered title', () async {
      final path = env.file('story.mp3', 800);
      final first = await env.importOne(path);
      final script = _Script([_keep]);
      final batch = batchOf(script);

      final summary = await batch.run([env.one(path)]);
      final second = summary.imported.single;
      expect(second.title, 'story (2)');
      expect(second.duplicateOfTitle, 'story');
      expect(second.bookId, isNot(first.book.id));
      expect(summary.keptBoth, [second]);
      expect(summary.announcement, '1 book imported');

      final third = (await batchOf(script).run([env.one(path)])).imported;
      expect(third.single.title, 'story (3)');

      // The original is untouched.
      final original = (await env.repo.getItem(first.book.id))! as LibraryBook;
      expect(original.title, 'story');
      expect(original.contentHash, first.book.contentHash);
      expect(
        env.tree(),
        unorderedEquals([
          '${first.book.id}/story.mp3',
          '${second.bookId}/story.mp3',
          '${third.single.bookId}/story.mp3',
        ]),
      );
    });

    test('a renamed original does not force a suffix', () async {
      final path = env.file('story.mp3', 800);
      final first = await env.importOne(path);
      await env.repo.rename(first.book.id, 'My copy');
      final summary = await batchOf(_Script([_keep])).run([env.one(path)]);
      expect(summary.imported.single.title, 'story');
    });
  });

  group('replace', () {
    Future<(LibraryBook, String, String)> setUpFiction() async {
      final folder = await env.repo.createFolder(title: 'Fiction');
      await env.repo.createFolder(title: 'Other');
      final path = env.file('story.mp3', 1000);
      final first = await env.importOne(path, parentId: folder.id);
      // A sibling after it, to see that the position is kept.
      await env.importOne(env.file('z.mp3', 900), parentId: folder.id);
      return (first.book, path, folder.id);
    }

    test('keeps id, progress, speed, folder and position', () async {
      final (book, path, folderId) = await setUpFiction();
      await env.store.setPosition(book.id, 600000);
      await env.store.setSpeed(book.id, 1.5);
      await env.store.flush();
      final progressBefore = (await env.store.getProgress(book.id))!;

      final summary = await batchOf(_Script([_replace])).run([env.one(path)]);

      expect(summary.imported, isEmpty);
      expect(summary.replaced.single.bookId, book.id);
      expect(summary.announcement, '0 books imported, 1 book replaced');
      final now = (await env.repo.getItem(book.id))! as LibraryBook;
      expect(now.parentId, folderId);
      expect(now.sortOrder, book.sortOrder);
      expect(now.title, book.title);
      expect(now.addedAt, book.addedAt);
      expect(await env.repo.listChildren(null), hasLength(2));
      expect(await env.repo.listChildren(folderId), hasLength(2));
      expect(await env.store.getProgress(book.id), progressBefore);
    });

    test(
      'the book now holds the incoming file and no orphan is left',
      () async {
        final (book, path, _) = await setUpFiction();
        await batchOf(_Script([_replace])).run([env.one(path)]);

        final details = (await env.repo.getBook(book.id))!;
        expect(details.files, hasLength(1));
        // The new copy was placed beside the old one, under a numbered name.
        expect(details.files.single.relativePath, 'story (2).mp3');
        expect(env.dirOf(book.id), ['story (2).mp3']);
        expect(
          File('${env.books}/${book.id}/story (2).mp3').readAsBytesSync(),
          File(path).readAsBytesSync(),
        );
        expect(details.files.single.durationMs, 1000000);
        expect(details.chapters, hasLength(1));
        expect(details.book.contentHash, book.contentHash);

        // Replacing again reuses the plain name; still one file.
        await batchOf(_Script([_replace])).run([env.one(path)]);
        expect(env.dirOf(book.id), ['story.mp3']);
        expect(
          (await env.repo.getBook(book.id))!.files.single.relativePath,
          'story.mp3',
        );
      },
    );

    test('a shorter new file clamps the saved position', () async {
      final (book, path, _) = await setUpFiction();
      await env.store.setPosition(book.id, 600000);
      await env.store.flush();
      env.reader.durationOverride = const Duration(minutes: 5);

      await batchOf(_Script([_replace])).run([env.one(path)]);

      final stored = await env.db.select(env.db.progress).get();
      final row = stored.singleWhere((r) => r.bookId == book.id);
      expect(row.positionMs, 300000);
      expect((await env.store.getProgress(book.id))!.positionMs, 300000);
    });

    test('a finished book stays finished, at the new end', () async {
      final (book, path, _) = await setUpFiction();
      await env.store.markFinished(book.id);
      env.reader.durationOverride = const Duration(minutes: 5);

      await batchOf(_Script([_replace])).run([env.one(path)]);

      final progress = (await env.store.getProgress(book.id))!;
      expect(progress.finished, isTrue);
      expect(progress.positionMs, 300000);
    });

    test('multi-file replace swaps all parts', () async {
      final parts = [env.file('p1.mp3', 800), env.file('p2.mp3', 700)];
      final request = ImportRequest(sourcePaths: parts, title: 'Two');
      final first = await env.pipeline().import(request) as ImportSucceeded;
      await batchOf(_Script([_replace])).run([request]);
      final details = (await env.repo.getBook(first.book.id))!;
      expect(details.files.map((f) => f.relativePath), [
        'p1 (2).mp3',
        'p2 (2).mp3',
      ]);
      expect(env.dirOf(first.book.id), ['p1 (2).mp3', 'p2 (2).mp3']);
    });

    test('a failure while copying leaves the original book intact', () async {
      final (book, path, _) = await setUpFiction();
      await env.store.setPosition(book.id, 600000);
      await env.store.flush();
      final filesBefore = env.tree();
      final detailsBefore = (await env.repo.getBook(book.id))!;
      final fs = HookedFileSystem(
        const IoImportFileSystem(),
        beforeWrite: (p, written, _) {
          if (p.endsWith(ImportLayout.tempSuffix) && written >= 0) {
            throw const ImportIoException(
              ImportIoErrorKind.storageFull,
              'disk full',
            );
          }
        },
      );

      final summary = await batchOf(
        _Script([_replace]),
        fs: fs,
      ).run([env.one(path)]);

      expect(summary.replaced, isEmpty);
      expect(summary.rejected.single.reason, RejectionReason.storageFull);
      expect(env.tree(), filesBefore);
      expect(env.dirOf(book.id), ['story.mp3']);
      final detailsAfter = (await env.repo.getBook(book.id))!;
      expect(detailsAfter.files.single.relativePath, 'story.mp3');
      expect(detailsAfter.files.single.id, detailsBefore.files.single.id);
      expect((await env.store.getProgress(book.id))!.positionMs, 600000);
    });

    test('a failure in the database swap leaves the original intact', () async {
      final (book, path, _) = await setUpFiction();
      await env.store.setPosition(book.id, 600000);
      await env.store.flush();
      final filesBefore = env.tree();
      final detailsBefore = (await env.repo.getBook(book.id))!;
      env.repo = DriftLibraryRepository(
        env.db,
        writeStepHook: (step) {
          if (step == 'content-inserted') throw StateError('killed');
        },
      );

      final summary = await batchOf(_Script([_replace])).run([env.one(path)]);

      expect(summary.replaced, isEmpty);
      expect(summary.rejected, hasLength(1));
      expect(env.tree(), filesBefore);
      env.repo = DriftLibraryRepository(env.db);
      final detailsAfter = (await env.repo.getBook(book.id))!;
      expect(detailsAfter.files.single.id, detailsBefore.files.single.id);
      expect(detailsAfter.files.single.relativePath, 'story.mp3');
      expect(detailsAfter.chapters.single.id, detailsBefore.chapters.single.id);
      expect((await env.store.getProgress(book.id))!.positionMs, 600000);
      expect(env.dirOf(book.id), ['story.mp3']);
    });

    test(
      'a failure deleting the old files keeps the new book and the marker',
      () async {
        final (book, path, _) = await setUpFiction();
        final fs = HookedFileSystemDeletes(const IoImportFileSystem());
        await batchOf(_Script([_replace]), fs: fs).run([env.one(path)]);
        // The swap committed.
        expect(
          (await env.repo.getBook(book.id))!.files.single.relativePath,
          'story (2).mp3',
        );
        expect(env.dirOf(book.id), contains(ImportLayout.inProgressMarker));
        expect(env.dirOf(book.id), contains('story.mp3'));

        // Next start: the old file and the marker go.
        final report = await env.pipeline().cleanUpStaleImports();
        expect(report.removedOrphanFiles, ['Books/${book.id}/story.mp3']);
        expect(env.dirOf(book.id), ['story (2).mp3']);
      },
    );

    test(
      'recovery of a replace that never committed keeps the old book',
      () async {
        final (book, path, _) = await setUpFiction();
        // What a crash after copying but before the swap leaves behind.
        final dir = '${env.books}/${book.id}';
        File('$dir/${ImportLayout.inProgressMarker}').writeAsStringSync('');
        File(path).copySync('$dir/story (2).mp3');
        File('$dir/${ImportLayout.tempName('x', 0)}').writeAsStringSync('par');

        final report = await env.pipeline().cleanUpStaleImports();

        expect(report.completedBooks, [book.id]);
        expect(report.removedOrphanFiles, ['Books/${book.id}/story (2).mp3']);
        expect(env.dirOf(book.id), ['story.mp3']);
      },
    );
  });

  group('apply to all', () {
    test('one choice answers every later duplicate of the batch', () async {
      final dup = [for (var i = 1; i <= 3; i++) env.file('dup$i.mp3', 800 + i)];
      for (final p in dup) {
        await env.importOne(p);
      }
      final fresh = [env.file('new1.mp3', 500), env.file('new2.mp3', 510)];
      final script = _Script([
        const DuplicateDecision(DuplicateChoice.skip, applyToAll: true),
      ]);

      final summary = await batchOf(script).run([
        env.one(dup[0]),
        env.one(fresh[0]),
        env.one(dup[1]),
        env.one(dup[2]),
        env.one(fresh[1]),
      ]);

      expect(script.asked, hasLength(1));
      expect(summary.skipped.map((s) => s.requestIndex), [0, 2, 3]);
      expect(summary.imported.map((b) => b.title), ['new1', 'new2']);
      expect(summary.announcement, '2 books imported, 3 duplicates skipped');
    });

    test('without apply to all every duplicate is asked', () async {
      final dup = [for (var i = 1; i <= 3; i++) env.file('d$i.mp3', 700 + i)];
      for (final p in dup) {
        await env.importOne(p);
      }
      final script = _Script([_skip, _keep, _replace]);
      final summary = await batchOf(script)
          .run([for (final p in dup) env.one(p)]);
      expect(script.asked, hasLength(3));
      expect(summary.skipped, hasLength(1));
      expect(summary.imported, hasLength(1));
      expect(summary.replaced, hasLength(1));
      expect(
        summary.announcement,
        '1 book imported, 1 book replaced, 1 duplicate skipped',
      );
    });

    test('apply to all with replace replaces them all', () async {
      final dup = [for (var i = 1; i <= 2; i++) env.file('r$i.mp3', 600 + i)];
      for (final p in dup) {
        await env.importOne(p);
      }
      final script = _Script([
        const DuplicateDecision(DuplicateChoice.replace, applyToAll: true),
      ]);
      final summary = await batchOf(script)
          .run([for (final p in dup) env.one(p)]);
      expect(script.asked, hasLength(1));
      expect(summary.replaced, hasLength(2));
      expect(summary.announcement, '0 books imported, 2 books replaced');
    });

    test('the memory ends with the batch', () async {
      final path = env.file('story.mp3', 800);
      await env.importOne(path);
      final script = _Script([
        const DuplicateDecision(DuplicateChoice.skip, applyToAll: true),
      ]);
      final batch = batchOf(script);
      await batch.run([env.one(path)]);
      await batch.run([env.one(path)]);
      expect(script.asked, hasLength(2));
    });
  });

  group('resolver failures and cancel', () {
    test('a resolver that throws rejects only that book', () async {
      final dup = env.file('dup.mp3', 800);
      await env.importOne(dup);
      final fresh = env.file('fresh.mp3', 500);
      final script = _Script([_skip])
        ..custom = (_) => Future.error(StateError('dialog crashed'));
      final before = env.tree();

      final summary = await batchOf(script).run([env.one(dup), env.one(fresh)]);

      expect(summary.rejected.single.fileName, 'dup.mp3');
      expect(summary.rejected.single.reason, RejectionReason.otherError);
      expect(summary.imported.map((b) => b.title), ['fresh']);
      expect(env.tree().where((p) => !p.endsWith('/fresh.mp3')), before);
    });

    test('a cancel choice cancels the batch cleanly', () async {
      final dup = env.file('dup.mp3', 800);
      await env.importOne(dup);
      final fresh = env.file('fresh.mp3', 500);
      final before = env.tree();
      final summary = await batchOf(
        _Script([const DuplicateDecision(DuplicateChoice.cancel)]),
      ).run([env.one(dup), env.one(fresh)]);
      expect(summary.cancelled, isTrue);
      expect(summary.notAttempted, ['dup.mp3', 'fresh.mp3']);
      expect(summary.imported, isEmpty);
      expect(env.tree(), before);
    });

    test(
      'cancelling the token while the question is open ends the wait',
      () async {
        final dup = env.file('dup.mp3', 800);
        await env.importOne(dup);
        final before = env.tree();
        final asked = Completer<void>();
        final script = _Script([_skip])
          ..custom = (_) {
            asked.complete();
            return Completer<DuplicateDecision>().future; // never answers
          };
        final token = ImportCancelToken();
        final run = batchOf(script).run([env.one(dup)], cancelToken: token);
        await asked.future;
        token.cancel();
        final summary = await run.timeout(const Duration(seconds: 5));
        expect(summary.cancelled, isTrue);
        expect(summary.notAttempted, ['dup.mp3']);
        expect(env.tree(), before);
        expect(await env.repo.listChildren(null), hasLength(1));
      },
    );
  });

  group('summary announcement', () {
    test('uses singular and plural correctly', () {
      ImportedBookEntry e(int i) =>
          ImportedBookEntry(bookId: '$i', title: 't$i', requestIndex: i);
      SkippedItem s(int i) =>
          SkippedItem(fileName: 'f$i', reason: 'duplicate', requestIndex: i);
      expect(
        ImportSummary(replaced: [e(1)], skipped: [s(2)]).announcement,
        '0 books imported, 1 book replaced, 1 duplicate skipped',
      );
      expect(
        ImportSummary(
          imported: [e(0)],
          replaced: [e(1), e(2)],
          skipped: [s(3), s(4)],
        ).announcement,
        '1 book imported, 2 books replaced, 2 duplicates skipped',
      );
    });
  });
}

/// Lets everything through except deletes of audio files, which fail like a
/// locked file would.
final class HookedFileSystemDeletes implements ImportFileSystem {
  HookedFileSystemDeletes(this.inner);

  final ImportFileSystem inner;

  @override
  Future<void> delete(String path) async {
    if (path.endsWith('/story.mp3')) {
      throw const ImportIoException(
        ImportIoErrorKind.permissionDenied,
        'locked',
      );
    }
    return inner.delete(path);
  }

  @override
  Future<ImportEntryInfo?> stat(String path) => inner.stat(path);

  @override
  Future<ChunkReader> openRead(String path) => inner.openRead(path);

  @override
  Future<ChunkWriter> createWrite(String path) => inner.createWrite(path);

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) =>
      inner.createDirectory(path, recursive: recursive);

  @override
  Future<void> rename(String from, String to) => inner.rename(from, to);

  @override
  Future<List<String>> list(String path) => inner.list(path);

  @override
  Future<String> resolveLinks(String path) => inner.resolveLinks(path);
}
