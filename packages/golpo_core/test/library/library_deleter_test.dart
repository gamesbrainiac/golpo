import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../support/delete_test_world.dart';

void main() {
  late DeleteWorld w;

  setUp(() async => w = await DeleteWorld.create());
  tearDown(() => w.close());

  group('deleting linked books', () {
    test('keeps every file on disk and releases the grant', () async {
      final other = await w.addBook('Emma', fileNames: ['dune.m4b']);
      // The linked book's display path equals a file of another book.
      final dune = await w.addLinkedBook(
        'Dune',
        'content://docs/dune.m4b',
        relativePath: 'dune.m4b',
      );
      final before = w.mem.filesUnder(deleteTestRoot).toList()..sort();
      final result = await w.deleter.delete(dune.id);
      expect(result, isA<DeleteCompleted>());
      expect(await w.repo.getItem(dune.id), isNull);
      expect(w.mem.filesUnder(deleteTestRoot).toList()..sort(), before);
      expect(w.fileExists('Books/${other.id}/dune.m4b'), isTrue);
      expect(w.documents.hasDocument('content://docs/dune.m4b'), isTrue);
      expect(await w.documents.persistedGrants(), isEmpty);
      expect(await w.repo.pendingGrantReleases(), isEmpty);
    });

    test('keeps a grant another part still uses', () async {
      w.documents.addTree('content://tree/t');
      LinkedLocation at(String name) => LinkedLocation(
        documentUri: 'content://tree/t/$name',
        grantUri: 'content://tree/t',
        displayName: name,
        modifiedAt: DateTime.utc(2026),
      );
      w.documents.seedGrant('content://tree/t');
      final a = await w.repo.createBook(
        NewBook(
          title: 'A',
          files: [NewBookFile(relativePath: 'a', link: at('a'))],
        ),
      );
      final b = await w.repo.createBook(
        NewBook(
          title: 'B',
          files: [NewBookFile(relativePath: 'b', link: at('b'))],
        ),
      );
      await w.deleter.delete(a.id);
      expect(await w.documents.persistedGrants(), hasLength(1));
      await w.deleter.delete(b.id);
      expect(await w.documents.persistedGrants(), isEmpty);
    });

    test('a failed release is a leftover the sweep retries', () async {
      final dune = await w.addLinkedBook('Dune', 'content://docs/dune.m4b');
      w.failRelease = true;
      final result = await w.deleter.delete(dune.id);
      expect(result, isA<DeleteCompleted>());
      expect(await w.repo.getItem(dune.id), isNull);
      expect(await w.repo.pendingGrantReleases(), ['content://docs/dune.m4b']);
      expect(await w.documents.persistedGrants(), hasLength(1));
      final stuck = await w.deleter.sweepLeftovers();
      expect(stuck.remainingGrants, ['content://docs/dune.m4b']);
      w.failRelease = false;
      final report = await w.deleter.sweepLeftovers();
      expect(report.releasedGrants, ['content://docs/dune.m4b']);
      expect(await w.documents.persistedGrants(), isEmpty);
      expect(await w.repo.pendingGrantReleases(), isEmpty);
    });
  });

  group('deleting a book', () {
    test('removes the row, progress, feature data, files and cover', () async {
      final dune = await w.addBook('Dune', fileNames: ['a.mp3', 'b.mp3']);
      final other = await w.addBook('Emma');
      final result = await w.deleter.delete(dune.id);
      expect(result, isA<DeleteCompleted>());
      expect((result as DeleteCompleted).deletedBookIds, [dune.id]);
      expect(await w.repo.getItem(dune.id), isNull);
      expect(await w.count('progress'), 1);
      expect(await w.count('sample_notes'), 1);
      expect(await w.count('sample_tags'), 1);
      expect(w.hasFilesUnder('Books/${dune.id}'), isFalse);
      expect(w.fileExists('Covers/${dune.id}.jpg'), isFalse);
      // The other book is untouched.
      expect(await w.repo.getItem(other.id), isNotNull);
      expect(w.fileExists('Books/${other.id}/part1.mp3'), isTrue);
      expect(w.fileExists('Covers/${other.id}.jpg'), isTrue);
      // No marker is left behind.
      expect(await w.fs.list('$deleteTestRoot/PendingDelete'), isEmpty);
    });

    test('closes up the siblings', () async {
      final a = await w.addBook('A');
      final b = await w.addBook('B');
      final c = await w.addBook('C');
      await w.deleter.delete(a.id);
      final left = await w.repo.listChildren(null);
      expect([for (final i in left) i.id], [b.id, c.id]);
      expect([for (final i in left) i.sortOrder], [0, 1]);
    });

    test('is idempotent and an unknown id deletes nothing', () async {
      final dune = await w.addBook('Dune');
      final keep = await w.addBook('Keep');
      await w.deleter.delete(dune.id);
      final again = await w.deleter.delete(dune.id);
      expect(again, isA<DeleteCompleted>());
      expect((again as DeleteCompleted).deletedBookIds, isEmpty);
      await w.deleter.delete('no-such-book');
      expect(w.fileExists('Books/${keep.id}/part1.mp3'), isTrue);
    });

    test('a book that is still importing keeps its files', () async {
      // The import marker and files exist, but no row yet.
      w.mem.addFile('$deleteTestRoot/Books/importing/part.mp3', [1]);
      final result = await w.deleter.delete('importing');
      expect((result as DeleteCompleted).deletedBookIds, isEmpty);
      expect(w.fileExists('Books/importing/part.mp3'), isTrue);
    });

    test('a book without files or cover on disk still goes', () async {
      final book = await w.addBook('Ghost');
      await w.mem.delete('$deleteTestRoot/Books/${book.id}');
      await w.mem.delete('$deleteTestRoot/Covers/${book.id}.jpg');
      final result = await w.deleter.delete(book.id);
      expect(result, isA<DeleteCompleted>());
      expect(await w.repo.getItem(book.id), isNull);
    });
  });

  group('the player', () {
    test('unloads the book before any file is removed', () async {
      final dune = await w.addBook('Dune');
      final events = <String>[];
      w.fs.onDelete = (p) => events.add('delete $p');
      final deleter = LibraryDeleter(
        repository: w.repo,
        resolver: const StorageResolver(FixedStorageRoot(deleteTestRoot)),
        fileSystem: w.fs,
        launcher: _OrderedLauncher(events),
      );
      await deleter.delete(dune.id);
      expect(events.first, 'unload ${dune.id}');
      expect(events.skip(1), isNotEmpty);
      expect(events.skip(1).every((e) => e.startsWith('delete ')), isTrue);
    });

    test('a failing unload changes nothing', () async {
      final dune = await w.addBook('Dune');
      final deleter = LibraryDeleter(
        repository: w.repo,
        resolver: const StorageResolver(FixedStorageRoot(deleteTestRoot)),
        fileSystem: w.fs,
        launcher: _ThrowingLauncher(),
      );
      final result = await deleter.delete(dune.id);
      expect(result, isA<DeleteFailed>());
      expect((result as DeleteFailed).bookTitle, 'Dune');
      expect(await w.repo.getItem(dune.id), isNotNull);
      expect(w.fs.deleted, isEmpty);
    });
  });

  group('deleting a folder', () {
    test('removes nested folders, books, files and covers', () async {
      final scifi = await w.repo.createFolder(title: 'Sci-fi');
      final inner = await w.repo.createFolder(
        title: 'Inner',
        parentId: scifi.id,
      );
      final b1 = await w.addBook('One', parentId: scifi.id);
      final b2 = await w.addBook('Two', parentId: inner.id);
      final b3 = await w.addBook('Three', parentId: inner.id);
      final loose = await w.addBook('Loose');
      final result = await w.deleter.delete(scifi.id);
      expect((result as DeleteCompleted).deletedBookIds.toSet(), {
        b1.id,
        b2.id,
        b3.id,
      });
      expect(await w.repo.getItem(scifi.id), isNull);
      expect(await w.repo.getItem(inner.id), isNull);
      for (final b in [b1, b2, b3]) {
        expect(w.hasFilesUnder('Books/${b.id}'), isFalse);
        expect(w.fileExists('Covers/${b.id}.jpg'), isFalse);
      }
      expect(w.fileExists('Books/${loose.id}/part1.mp3'), isTrue);
      expect(await w.count('progress'), 1);
      expect(await w.count('sample_notes'), 1);
      expect(w.launcher.unloaded.toSet(), {b1.id, b2.id, b3.id});
    });

    test('an empty folder is deleted', () async {
      final f = await w.repo.createFolder(title: 'Empty');
      await w.deleter.delete(f.id);
      expect(await w.repo.getItem(f.id), isNull);
    });

    test('counts books and subfolders without changing anything', () async {
      final scifi = await w.repo.createFolder(title: 'Sci-fi');
      final inner = await w.repo.createFolder(
        title: 'Inner',
        parentId: scifi.id,
      );
      await w.addBook('One', parentId: scifi.id);
      await w.addBook('Two', parentId: inner.id);
      await w.addBook('Outside');
      final impact = await w.deleter.impact(scifi.id);
      expect(impact.exists, isTrue);
      expect(impact.bookCount, 2);
      expect(impact.folderCount, 1);
      final single = await w.deleter.impact((await w.addBook('B')).id);
      expect((single.bookCount, single.folderCount), (1, 0));
      expect((await w.deleter.impact('missing')).exists, isFalse);
      expect(w.fs.deleted, isEmpty);
    });

    test(
      'a failure part way keeps the folder and the remaining books',
      () async {
        final f = await w.repo.createFolder(title: 'Series');
        final a = await w.addBook('A', parentId: f.id, id: 'book-a');
        final b = await w.addBook('B', parentId: f.id, id: 'book-b');
        final c = await w.addBook('C', parentId: f.id, id: 'book-c');
        w.fs.failDeleteContaining.add('Books/book-b');
        final result = await w.deleter.delete(f.id);
        expect(result, isA<DeleteFailed>());
        final failed = result as DeleteFailed;
        expect(failed.bookTitle, 'B');
        expect(failed.deletedBookIds, [a.id]);
        expect(await w.repo.getItem(a.id), isNull);
        expect(await w.repo.getItem(b.id), isNotNull);
        expect(await w.repo.getItem(c.id), isNotNull);
        expect(await w.repo.getItem(f.id), isNotNull);
        // A retry after the problem is fixed finishes the job.
        w.fs.failDeleteContaining.clear();
        final retry = await w.deleter.delete(f.id);
        expect(retry, isA<DeleteCompleted>());
        expect(await w.repo.getItem(f.id), isNull);
        expect(w.hasFilesUnder('Books'), isFalse);
      },
    );
  });

  group('failure handling', () {
    test('a file that cannot be removed keeps the book and its data', () async {
      final dune = await w.addBook('Dune');
      w.fs.failDeleteContaining.add('Books/${dune.id}');
      final result = await w.deleter.delete(dune.id);
      expect(result, isA<DeleteFailed>());
      expect((result as DeleteFailed).bookTitle, 'Dune');
      expect(result.bookId, dune.id);
      expect(await w.repo.getItem(dune.id), isNotNull);
      expect(await w.count('progress'), 1);
      expect(await w.count('sample_notes'), 1);
      expect(w.fileExists('Covers/${dune.id}.jpg'), isTrue);
    });

    test(
      'a cover that cannot be removed is a leftover the sweep retries',
      () async {
        final dune = await w.addBook('Dune');
        w.fs.failDeleteContaining.add('Covers/${dune.id}.jpg');
        final result = await w.deleter.delete(dune.id);
        expect(result, isA<DeleteCompletedWithLeftovers>());
        final left = result as DeleteCompletedWithLeftovers;
        expect(left.deletedBookIds, [dune.id]);
        expect(left.leftovers, ['Covers/${dune.id}.jpg']);
        expect(await w.repo.getItem(dune.id), isNull);
        expect(w.hasFilesUnder('Books/${dune.id}'), isFalse);
        expect(w.fileExists('Covers/${dune.id}.jpg'), isTrue);
        expect(await w.fs.list('$deleteTestRoot/PendingDelete'), [dune.id]);

        // Still locked: nothing is lost, the marker stays.
        final stuck = await w.deleter.sweepLeftovers();
        expect(stuck.remaining, [dune.id]);
        expect(w.fileExists('Covers/${dune.id}.jpg'), isTrue);

        w.fs.failDeleteContaining.clear();
        final report = await w.deleter.sweepLeftovers();
        expect(report.cleaned, [dune.id]);
        expect(report.remaining, isEmpty);
        expect(w.fileExists('Covers/${dune.id}.jpg'), isFalse);
        expect(await w.fs.list('$deleteTestRoot/PendingDelete'), isEmpty);
      },
    );

    test(
      'the sweep never removes the files of a book that still exists',
      () async {
        final dune = await w.addBook('Dune');
        w.fs.failDeleteContaining.add('Books/${dune.id}');
        await w.deleter.delete(dune.id);
        w.fs.failDeleteContaining.clear();
        final report = await w.deleter.sweepLeftovers();
        expect(report.cleaned, isEmpty);
        expect(w.fileExists('Books/${dune.id}/part1.mp3'), isTrue);
        expect(await w.fs.list('$deleteTestRoot/PendingDelete'), isEmpty);
      },
    );

    test('a sweep finishes a delete that crashed after the row went', () async {
      final dune = await w.addBook('Dune');
      // The state after a crash: row gone, marker, files and cover remain.
      await w.fs.createDirectory(
        '$deleteTestRoot/PendingDelete',
        recursive: true,
      );
      await (await w.fs.createWrite('$deleteTestRoot/PendingDelete/${dune.id}'))
          .close();
      await w.repo.delete(dune.id);
      final report = await w.deleter.sweepLeftovers();
      expect(report.cleaned, [dune.id]);
      expect(w.hasFilesUnder('Books'), isFalse);
      expect(w.hasFilesUnder('Covers'), isFalse);
    });

    test('a sweep with no markers does nothing', () async {
      final report = await w.deleter.sweepLeftovers();
      expect(report.cleaned, isEmpty);
      expect(report.remaining, isEmpty);
    });
  });

  group('path safety', () {
    test(
      'a stored cover path with .. deletes nothing outside Covers',
      () async {
        final dune = await w.addBook('Dune', withCover: false);
        w.mem.addFile('$deleteTestRoot/precious.txt', [1]);
        w.mem.addFile('/outside/precious.txt', [1]);
        await w.db.customStatement(
          "UPDATE items SET cover_path = 'Covers/../precious.txt' "
          "WHERE id = '${dune.id}'",
        );
        await w.deleter.delete(dune.id);
        expect(w.mem.lengthOf('$deleteTestRoot/precious.txt'), 1);
        expect(w.mem.lengthOf('/outside/precious.txt'), 1);
      },
    );

    test('a cover path in another directory is not deleted', () async {
      final dune = await w.addBook('Dune', withCover: false);
      w.mem.addFile('$deleteTestRoot/Books/other/keep.mp3', [1]);
      await w.db.customStatement(
        "UPDATE items SET cover_path = 'Books/other/keep.mp3' "
        "WHERE id = '${dune.id}'",
      );
      await w.deleter.delete(dune.id);
      expect(w.fileExists('Books/other/keep.mp3'), isTrue);
    });

    test('a book id that is not a safe name deletes no files', () async {
      w.mem.addFile('/outside/precious.txt', [1]);
      // Raw insert: a damaged database could hold such an id.
      await w.db.customStatement(
        'INSERT INTO items (id, kind, title, sort_order, added_at) '
        "VALUES ('../../outside', 'book', 'Evil', 0, 0)",
      );
      final result = await w.deleter.delete('../../outside');
      expect(result, isA<DeleteFailed>());
      expect(w.mem.lengthOf('/outside/precious.txt'), 1);
      expect(w.fs.deleted.where((p) => p.contains('outside')), isEmpty);
    });

    test(
      'a Books directory that links outside the root is not touched',
      () async {
        final dune = await w.addBook('Dune');
        w.fs.links['$deleteTestRoot/Books'] = '/elsewhere/Books';
        final result = await w.deleter.delete(dune.id);
        expect(result, isA<DeleteFailed>());
        expect(w.fileExists('Books/${dune.id}/part1.mp3'), isTrue);
        expect(await w.repo.getItem(dune.id), isNotNull);
      },
    );
  });

  group('on a real directory', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('golpo_delete_');
    });
    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    LibraryDeleter deleterOn(LibraryRepository repo) => LibraryDeleter(
      repository: repo,
      resolver: StorageResolver(FixedStorageRoot(dir.path)),
      fileSystem: const IoImportFileSystem(),
      launcher: RecordingBookLauncher([]),
    );

    test('removes the book directory and cover from disk', () async {
      final book = await w.repo.createBook(
        const NewBook(
          title: 'Dune',
          files: [NewBookFile(relativePath: 'a.mp3')],
        ),
      );
      final bookDir = Directory('${dir.path}/Books/${book.id}')
        ..createSync(recursive: true);
      File('${bookDir.path}/a.mp3').writeAsBytesSync([1, 2]);
      Directory('${bookDir.path}/sub').createSync();
      File('${bookDir.path}/sub/b.mp3').writeAsBytesSync([3]);
      final cover = File('${dir.path}/Covers/${book.id}.jpg')
        ..createSync(recursive: true);
      final keep = File('${dir.path}/Books/keep/x.mp3')
        ..createSync(recursive: true);
      final result = await deleterOn(w.repo).delete(book.id);
      expect(result, isA<DeleteCompleted>());
      expect(bookDir.existsSync(), isFalse);
      expect(cover.existsSync(), isFalse);
      expect(keep.existsSync(), isTrue);
    });

    test('a symbolic link inside the book directory is not followed', () async {
      final outside = Directory.systemTemp.createTempSync('golpo_outside_');
      addTearDown(() => outside.deleteSync(recursive: true));
      File('${outside.path}/precious.txt').writeAsStringSync('keep');
      final book = await w.repo.createBook(const NewBook(title: 'Dune'));
      final bookDir = Directory('${dir.path}/Books/${book.id}')
        ..createSync(recursive: true);
      Link('${bookDir.path}/link').createSync(outside.path);
      await deleterOn(w.repo).delete(book.id);
      expect(bookDir.existsSync(), isFalse);
      expect(File('${outside.path}/precious.txt').existsSync(), isTrue);
    });

    test(
      'the book directory itself being a link is removed as a link',
      () async {
        final outside = Directory.systemTemp.createTempSync('golpo_outside_');
        addTearDown(() => outside.deleteSync(recursive: true));
        File('${outside.path}/precious.txt').writeAsStringSync('keep');
        final book = await w.repo.createBook(const NewBook(title: 'Dune'));
        Directory('${dir.path}/Books').createSync(recursive: true);
        Link('${dir.path}/Books/${book.id}').createSync(outside.path);
        await deleterOn(w.repo).delete(book.id);
        expect(File('${outside.path}/precious.txt').existsSync(), isTrue);
      },
    );

    test(
      'a Books directory that is a link out of the root is refused',
      () async {
        final outside = Directory.systemTemp.createTempSync('golpo_outside_');
        addTearDown(() => outside.deleteSync(recursive: true));
        final book = await w.repo.createBook(const NewBook(title: 'Dune'));
        Directory('${outside.path}/${book.id}').createSync();
        File('${outside.path}/${book.id}/a.mp3').writeAsBytesSync([1]);
        Link('${dir.path}/Books').createSync(outside.path);
        final result = await deleterOn(w.repo).delete(book.id);
        expect(result, isA<DeleteFailed>());
        expect(File('${outside.path}/${book.id}/a.mp3').existsSync(), isTrue);
        expect(await w.repo.getItem(book.id), isNotNull);
      },
    );
  });
}

final class _OrderedLauncher implements BookLauncher {
  _OrderedLauncher(this.events);
  final List<String> events;

  @override
  Future<void> unload(String bookId) async => events.add('unload $bookId');

  @override
  Future<BookLaunchResult> open(String bookId) async => BookLaunchResult.opened;

  @override
  Future<BookLaunchResult> resume(String bookId) async =>
      BookLaunchResult.opened;
}

final class _ThrowingLauncher extends _OrderedLauncher {
  _ThrowingLauncher() : super([]);

  @override
  Future<void> unload(String bookId) async => throw StateError('stuck');
}
