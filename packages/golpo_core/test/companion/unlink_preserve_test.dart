// Tests of keeping a text's matches, correction points and reading position
// when it is unlinked with "Keep file" (add-companion-texts task 1.26; owner
// decision of 2026-12-21): relink restores, a different audiobook starts
// fresh, and deleting the file, the audiobook or taking the link removes.

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../support/companion_link_world.dart';
import '../support/delete_test_world.dart' show RecordingBookLauncher;

late CompanionLinkWorld _w;
late DriftLibraryRepository _repo;
late LibraryDeleter _deleter;

CompanionTextService get _service => _w.service;

const _seeded = (matches: 2, positions: 1, corrections: 1);
const _none = (matches: 0, positions: 0, corrections: 0);

Future<CompanionTextLink> _link(
  String bookId, {
  bool replace = false,
  String title = 'The Sample',
}) async {
  _w.converter.title = title;
  final source = await _w.pick('b.epub', _w.fixture('sample-book.epub'));
  final outcome = await _service
      .link(source, bookId: bookId, replace: replace)
      .outcome;
  expect(outcome, isA<CompanionLinked>(), reason: '$outcome');
  return (outcome as CompanionLinked).link;
}

/// A book with a linked text and seeded data, then unlinked with Keep file.
Future<(String, CompanionTextLink)> _kept([String title = 'Dracula']) async {
  final book = await _w.addBook(title, chapters: 2);
  final text = await _link(book);
  await _w.seedBookData(book);
  await _service.unlink(book, choice: UnlinkChoice.keepFile);
  return (book, text);
}

/// A book with a linked text, seeded data and the whole-book switch on, then
/// unlinked with Keep file.
Future<(String, CompanionTextLink)> _keptFlagged() async {
  final book = await _w.addBook('Dracula', chapters: 2);
  final text = await _link(book);
  await _w.seedBookData(book);
  expect(await WholeBookEstimateStore(_w.db).set(book, on: true), isTrue);
  await _service.unlink(book, choice: UnlinkChoice.keepFile);
  return (book, text);
}

void main() {
  setUp(() {
    _w = CompanionLinkWorld.create();
    _repo = DriftLibraryRepository(_w.db);
    _deleter = LibraryDeleter(
      repository: _repo,
      resolver: StorageResolver(FixedStorageRoot(_w.storage)),
      fileSystem: const IoImportFileSystem(),
      launcher: RecordingBookLauncher([]),
    );
  });
  tearDown(() => _w.dispose());

  test('keep then relink restores the data and tells the hook', () async {
    final (book, text) = await _kept();
    expect(await _w.bookData(book), _seeded);
    expect(await _w.db.preservedTextOf(book), text.id);
    _w.hookRestored.clear();

    final outcome = await _service.linkUnlinkedText(text.id, bookId: book);

    expect((outcome as CompanionLinked).restored, isTrue);
    expect(await _w.bookData(book), _seeded);
    expect(await _w.manualMatches(book), 1);
    expect(await _w.db.preservedTextOf(book), isNull);
    expect(_w.hookRestored, [true]);
  });

  test('keep then link the text to another audiobook starts fresh', () async {
    final (book, text) = await _kept();
    final other = await _w.addBook('Carmilla', chapters: 2);

    final outcome = await _service.linkUnlinkedText(text.id, bookId: other);

    expect((outcome as CompanionLinked).restored, isFalse);
    expect(await _w.bookData(other), _none);
    expect(_w.hookRestored.last, isFalse);
    // The pair (book, text) is still preserved for the original audiobook.
    expect(await _w.bookData(book), _seeded);
    expect(await _w.db.preservedTextOf(book), text.id);
    // Unlink it again from the other book: back to the first one restores.
    await _service.unlink(other, choice: UnlinkChoice.keepFile);
    final back = await _service.linkUnlinkedText(text.id, bookId: book);
    expect((back as CompanionLinked).restored, isTrue);
    expect(await _w.bookData(book), _seeded);
  });

  test('keep then delete the file removes the preserved data', () async {
    final (book, text) = await _kept();

    expect(await _service.deleteUnlinkedText(text.id), isTrue);

    expect(await _w.bookData(book), _none);
    expect(await _w.db.preservedTextOf(book), isNull);
    expect(_w.textDirectories(), isEmpty);
  });

  test('deleting the file from another audiobook removes it too', () async {
    final (book, text) = await _kept();
    final other = await _w.addBook('Carmilla', chapters: 2);
    await _service.linkUnlinkedText(text.id, bookId: other);

    await _service.unlink(other, choice: UnlinkChoice.deleteFile);

    expect(await _w.bookData(book), _none);
    expect(await _w.db.preservedTextOf(book), isNull);
  });

  for (final alsoDeleteText in [false, true]) {
    test('keep then delete the audiobook (also delete text: '
        '$alsoDeleteText) removes the preserved data', () async {
      final (book, text) = await _kept();

      final result = await _deleter.delete(
        book,
        alsoDeleteText: alsoDeleteText,
      );

      expect(result, isA<DeleteCompleted>());
      expect(await _w.bookData(book), _none);
      expect(await _w.db.preservedTextOf(book), isNull);
      // The text itself stays unlinked: only the preserved rows are gone.
      expect(await _service.textById(text.id), isNotNull);
    });
  }

  test('keep then link another text removes the preserved data', () async {
    final (book, text) = await _kept();

    final second = await _link(book, title: 'Another');

    expect(second.id, isNot(text.id));
    expect(await _w.bookData(book), _none);
    expect(await _w.db.preservedTextOf(book), isNull);
    // Going back to the first text does not bring anything back.
    final back = await _service.linkUnlinkedText(
      text.id,
      bookId: book,
      replace: true,
    );
    expect((back as CompanionLinked).restored, isFalse);
    expect(await _w.bookData(book), _none);
  });

  test('keep then link another unlinked text removes it too', () async {
    final (book, text) = await _kept();
    final spareBook = await _w.addBook('Emma');
    final spare = await _link(spareBook, title: 'Spare');
    await _service.unlink(spareBook, choice: UnlinkChoice.keepFile);

    final outcome = await _service.linkUnlinkedText(spare.id, bookId: book);

    expect((outcome as CompanionLinked).restored, isFalse);
    expect(await _w.bookData(book), _none);
    expect(await _service.textById(text.id), isNotNull);
  });

  test('delete file on unlink still removes everything', () async {
    final book = await _w.addBook('Dracula', chapters: 2);
    await _link(book);
    await _w.seedBookData(book);

    await _service.unlink(book, choice: UnlinkChoice.deleteFile);

    expect(await _w.bookData(book), _none);
    expect(await _w.db.preservedTextOf(book), isNull);
  });

  test('keep then relink to the same audiobook keeps the flag on', () async {
    final (book, text) = await _keptFlagged();
    final store = WholeBookEstimateStore(_w.db);
    expect(await store.isOn(book), isFalse, reason: 'unlinked: no estimate');

    final outcome = await _service.linkUnlinkedText(text.id, bookId: book);

    expect((outcome as CompanionLinked).restored, isTrue);
    expect(await store.isOn(book), isTrue);
  });

  test(
    'keep then link the text to another audiobook turns the flag off',
    () async {
      final (_, text) = await _keptFlagged();
      final store = WholeBookEstimateStore(_w.db);
      final other = await _w.addBook('Carmilla', chapters: 2);

      final outcome = await _service.linkUnlinkedText(text.id, bookId: other);

      expect((outcome as CompanionLinked).restored, isFalse);
      expect(await store.isOn(other), isFalse);
      expect((await _service.textById(text.id))!.wholeBookEstimate, isFalse);
    },
  );

  test('a brand-new linked text starts with the flag off', () async {
    final book = await _w.addBook('Dracula', chapters: 2);
    await _link(book);
    expect(await WholeBookEstimateStore(_w.db).isOn(book), isFalse);
  });

  test('replacing the text: the new text starts off, and the old text '
      'resets on its next link to another audiobook', () async {
    final book = await _w.addBook('Dracula', chapters: 2);
    final first = await _link(book);
    final store = WholeBookEstimateStore(_w.db);
    await store.set(book, on: true);

    final second = await _link(book, replace: true, title: 'Another');
    expect(second.id, isNot(first.id));
    expect(await store.isOn(book), isFalse);

    // The old text is unlinked and its row still says on; it does not matter:
    // its next link to another audiobook starts the switch off.
    expect((await _service.textById(first.id))!.wholeBookEstimate, isTrue);
    final other = await _w.addBook('Carmilla', chapters: 2);
    await _service.linkUnlinkedText(first.id, bookId: other);
    expect(await store.isOn(other), isFalse);
  });
}
