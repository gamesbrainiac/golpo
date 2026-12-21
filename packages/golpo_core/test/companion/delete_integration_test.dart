// Tests of deleting an audiobook that has a companion text (add-companion-texts
// task 1.12): keep (default) and delete choices, the same transaction, a
// failing transaction and a failing file removal.
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../support/companion_link_world.dart';
import '../support/delete_test_world.dart' show RecordingBookLauncher;

late CompanionLinkWorld _w;

/// The real file system whose deletes below `Texts/` can be made to fail.
final class _TextsFs implements ImportFileSystem {
  _TextsFs();

  final _inner = const IoImportFileSystem();
  var failTextDeletes = false;

  @override
  Future<void> delete(String path) async {
    if (failTextDeletes && path.contains('/Texts/')) {
      throw ImportIoException(
        ImportIoErrorKind.permissionDenied,
        'Cannot delete $path',
      );
    }
    await _inner.delete(path);
  }

  @override
  Future<String> resolveLinks(String path) => _inner.resolveLinks(path);

  @override
  Future<ImportEntryInfo?> stat(String path) => _inner.stat(path);

  @override
  Future<ChunkReader> openRead(String path) => _inner.openRead(path);

  @override
  Future<ChunkWriter> createWrite(String path) => _inner.createWrite(path);

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) =>
      _inner.createDirectory(path, recursive: recursive);

  @override
  Future<void> rename(String from, String to) => _inner.rename(from, to);

  @override
  Future<List<String>> list(String path) => _inner.list(path);
}

late _TextsFs _fs;
late DriftLibraryRepository _repo;
late LibraryDeleter _deleter;

Future<CompanionTextLink> _linkedBook(String title) async {
  final bookId = await _w.addBook(title, chapters: 2);
  final source = await _w.pick('$title.epub', _w.fixture('sample-book.epub'));
  final outcome = await _w.service.link(source, bookId: bookId).outcome;
  expect(outcome, isA<CompanionLinked>(), reason: '$outcome');
  await _w.seedBookData(bookId);
  return (outcome as CompanionLinked).link;
}

void main() {
  setUp(() {
    _w = CompanionLinkWorld.create();
    _fs = _TextsFs();
    _repo = DriftLibraryRepository(_w.db);
    _deleter = LibraryDeleter(
      repository: _repo,
      resolver: StorageResolver(FixedStorageRoot(_w.storage)),
      fileSystem: _fs,
      launcher: RecordingBookLauncher([]),
    );
  });
  tearDown(() => _w.dispose());

  test('the impact names the linked texts', () async {
    final text = await _linkedBook('Dracula');
    final impact = await _deleter.impact(text.bookId!);
    expect(impact.textIds, [text.id]);
    expect((await _deleter.impact('nope')).textIds, isEmpty);
  });

  group('keep (the default)', () {
    test('the book goes, the text becomes an unlinked text', () async {
      final text = await _linkedBook('Dracula');
      final bookId = text.bookId!;

      final result = await _deleter.delete(bookId);

      expect(result, isA<DeleteCompleted>());
      expect(await _repo.getItem(bookId), isNull);
      expect(await _w.bookData(bookId), (
        matches: 0,
        positions: 0,
        corrections: 0,
      ));
      final unlinked = await _w.service.unlinkedTexts();
      expect(unlinked.map((t) => t.id), [text.id]);
      expect(unlinked.single.bookId, isNull);
      expect(_w.textDirectories(), [text.id]);
      expect(_w.filesBelow('${_w.textsDirectory}/${text.id}'), isNotEmpty);
    });
  });

  group('delete', () {
    test('rows, files and derived data are removed', () async {
      final text = await _linkedBook('Dracula');
      final bookId = text.bookId!;

      final result = await _deleter.delete(bookId, alsoDeleteText: true);

      expect(result, isA<DeleteCompleted>());
      expect(await _repo.getItem(bookId), isNull);
      expect(await _w.allTextRows(), isEmpty);
      expect(await _w.service.unlinkedTexts(), isEmpty);
      expect(await _w.bookData(bookId), (
        matches: 0,
        positions: 0,
        corrections: 0,
      ));
      expect(_w.textDirectories(), isEmpty);
    });

    test('a book without a text is deleted as before', () async {
      final bookId = await _w.addBook('Emma');
      final result = await _deleter.delete(bookId, alsoDeleteText: true);
      expect(result, isA<DeleteCompleted>());
      expect(await _repo.getItem(bookId), isNull);
    });

    test('a folder applies the choice to every book in it', () async {
      final folder = await _repo.createFolder(title: 'Gothic');
      final a = await _linkedBook('Dracula');
      final b = await _linkedBook('Carmilla');
      final c = await _linkedBook('Frankenstein');
      await _repo.move(a.bookId!, newParentId: folder.id);
      await _repo.move(b.bookId!, newParentId: folder.id);

      final result = await _deleter.delete(folder.id, alsoDeleteText: true);

      expect(result, isA<DeleteCompleted>());
      final left = await _w.allTextRows();
      expect(left.map((r) => r.id), [c.id]);
      expect(left.single.bookId, c.bookId);
      expect(_w.textDirectories(), [c.id]);
    });

    test('a folder with the default keeps every text, unlinked', () async {
      final folder = await _repo.createFolder(title: 'Gothic');
      final a = await _linkedBook('Dracula');
      final b = await _linkedBook('Carmilla');
      await _repo.move(a.bookId!, newParentId: folder.id);
      await _repo.move(b.bookId!, newParentId: folder.id);

      await _deleter.delete(folder.id);

      final unlinked = await _w.service.unlinkedTexts();
      expect(unlinked.map((t) => t.id).toSet(), {a.id, b.id});
      expect(_w.textDirectories().toSet(), {a.id, b.id});
    });

    test(
      'a file that cannot be removed is a leftover, rows stay gone',
      () async {
        final text = await _linkedBook('Dracula');
        _fs.failTextDeletes = true;

        final result = await _deleter.delete(
          text.bookId!,
          alsoDeleteText: true,
        );

        expect(result, isA<DeleteCompletedWithLeftovers>());
        expect((result as DeleteCompletedWithLeftovers).leftovers, [
          'Texts/${text.id}',
        ]);
        expect(await _repo.getItem(text.bookId!), isNull);
        expect(await _w.allTextRows(), isEmpty);
        expect(await _w.service.unlinkedTexts(), isEmpty);
        // The directory is left behind and a marker lets the sweep retry.
        expect(_w.textDirectories(), [text.id]);
        final stuck = await _deleter.sweepLeftovers();
        expect(stuck.remaining, ['text-${text.id}']);
        expect(_w.textDirectories(), [text.id]);
        _fs.failTextDeletes = false;
        final report = await _deleter.sweepLeftovers();
        expect(report.cleaned, ['text-${text.id}']);
        expect(_w.textDirectories(), isEmpty);
      },
    );
  });
}
