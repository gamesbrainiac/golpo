import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

import '../support/delete_test_world.dart';

Uint8List _png(int w, int h) => img.encodePng(
  img.Image(width: w, height: h)..clear(img.ColorRgb8(1, 2, 3)),
);

void main() {
  late DeleteWorld world;
  late BookEditor editor;
  late LibraryBook book;
  var tick = 0;

  setUp(() async {
    world = await DeleteWorld.create();
    tick = 0;
    editor = BookEditor(
      repository: world.repo,
      resolver: const StorageResolver(FixedStorageRoot(deleteTestRoot)),
      fileSystem: world.fs,
      clock: () => DateTime.fromMicrosecondsSinceEpoch(++tick),
    );
    book = await world.addBook('Dune');
    await world.db.customStatement(
      'UPDATE items SET cover_path = ? WHERE id = ?',
      ['Covers/${book.id}.jpg', book.id],
    );
  });
  tearDown(() => world.close());

  Future<LibraryBook> current() async =>
      (await world.repo.getItem(book.id))! as LibraryBook;

  test('an empty or blank title is rejected and nothing changes', () async {
    for (final title in ['', '   \n']) {
      final result = await editor.edit(book.id, BookEdit(title: title));
      expect((result as BookEditRejected).problem, BookEditProblem.emptyTitle);
    }
    expect((await current()).title, 'Dune');
  });

  test(
    'details are saved as the user\'s; a refused one names its field',
    () async {
      final ok = await editor.edit(
        book.id,
        const BookEdit(
          narrators: FieldChange(['Ana Reis']),
          isbn: FieldChange('978-0-306-40615-7'),
        ),
      );
      expect(ok, isA<BookEdited>());
      final meta = (await world.repo.getMetadata(book.id))!;
      expect(meta.narrators.value, ['Ana Reis']);
      expect(meta.narrators.source, const DetailSource.user());
      expect(meta.isbn.value, '9780306406157');

      final bad = await editor.edit(
        book.id,
        const BookEdit(
          publisher: FieldChange('Fine'),
          releaseDate: FieldChange('last week'),
        ),
      );
      final rejected = bad as BookEditRejected;
      expect(rejected.problem, BookEditProblem.detailInvalid);
      expect(rejected.field, MissingDetail.releaseDate);
      expect((await world.repo.getMetadata(book.id))!.publisher.value, isNull);

      final cleared = await editor.edit(
        book.id,
        const BookEdit(narrators: FieldChange(null)),
      );
      expect(cleared, isA<BookEdited>());
      expect(
        (await world.repo.getMetadata(book.id))!.narrators.isCleared,
        isTrue,
      );
    },
  );

  test('a title is trimmed and limited', () async {
    final ok = await editor.edit(book.id, const BookEdit(title: '  Dune 2 '));
    expect((ok as BookEdited).item.title, 'Dune 2');
    final long = await editor.edit(
      book.id,
      BookEdit(title: 'x' * (maxBookTitleLength + 1)),
    );
    expect((long as BookEditRejected).problem, BookEditProblem.titleTooLong);
    final author = await editor.edit(
      book.id,
      BookEdit(author: FieldChange('y' * (maxAuthorLength + 1))),
    );
    expect((author as BookEditRejected).problem, BookEditProblem.authorTooLong);
    expect((await current()).title, 'Dune 2');
  });

  test('author is set, trimmed and cleared', () async {
    await editor.edit(
      book.id,
      const BookEdit(author: FieldChange(' Herbert ')),
    );
    expect((await current()).author, 'Herbert');
    await editor.edit(book.id, const BookEdit(author: FieldChange('  ')));
    expect((await current()).author, isNull);
  });

  test('an unknown id and a folder with an author are refused', () async {
    expect(
      ((await editor.edit(
        'nope',
        const BookEdit(title: 'x'),
      )) as BookEditRejected).problem,
      BookEditProblem.notFound,
    );
    final folder = await world.repo.createFolder(title: 'F');
    final renamed = await editor.edit(folder.id, const BookEdit(title: 'G'));
    expect((renamed as BookEdited).item.title, 'G');
    expect(
      ((await editor.edit(
        folder.id,
        const BookEdit(author: FieldChange('a')),
      )) as BookEditRejected).problem,
      BookEditProblem.notFound,
    );
  });

  test(
    'a custom cover is bounded; removing it restores the embedded one',
    () async {
      final set = await editor.edit(
        book.id,
        BookEdit(cover: CoverChange.set(_png(3000, 1000))),
      );
      final first = (set as BookEdited).item as LibraryBook;
      expect(BookEditor.isCustomCover(first.coverPath), isTrue);
      expect(world.fileExists(first.coverPath!), isTrue);
      // The embedded cover stays next to it.
      expect(world.fileExists('Covers/${book.id}.jpg'), isTrue);

      // Replacing deletes the previous custom file.
      final again = await editor.edit(
        book.id,
        BookEdit(cover: CoverChange.set(_png(10, 10))),
      );
      final second = (again as BookEdited).item as LibraryBook;
      expect(second.coverPath, isNot(first.coverPath));
      expect(world.fileExists(first.coverPath!), isFalse);

      await editor.edit(book.id, const BookEdit(cover: CoverChange.remove()));
      expect((await current()).coverPath, 'Covers/${book.id}.jpg');
      expect(world.fileExists(second.coverPath!), isFalse);
    },
  );

  test('an unreadable image is refused and nothing is written', () async {
    final result = await editor.edit(
      book.id,
      BookEdit(cover: CoverChange.set(Uint8List.fromList([1, 2, 3]))),
    );
    expect(
      (result as BookEditRejected).problem,
      BookEditProblem.coverUnreadable,
    );
    expect(world.mem.filesUnder('$deleteTestRoot/Covers'), hasLength(1));
    expect((await current()).coverPath, 'Covers/${book.id}.jpg');
  });

  test('a failed row update removes the new cover file again', () async {
    final failing = BookEditor(
      repository: DriftLibraryRepository(
        world.db,
        writeStepHook: (step) {
          if (step == 'book-edited') throw StateError('killed');
        },
      ),
      resolver: const StorageResolver(FixedStorageRoot(deleteTestRoot)),
      fileSystem: world.fs,
    );
    final result = await failing.edit(
      book.id,
      BookEdit(title: 'New', cover: CoverChange.set(_png(10, 10))),
    );
    expect((result as BookEditRejected).problem, BookEditProblem.failed);
    expect(world.mem.filesUnder('$deleteTestRoot/Covers'), hasLength(1));
    final now = await current();
    expect(now.title, 'Dune');
    expect(await world.repo.editedByUser(book.id), isEmpty);
  });

  group('enrichment loses to a user edit', () {
    test('a removed cover is not filled again', () async {
      await editor.edit(book.id, const BookEdit(cover: CoverChange.remove()));
      expect((await current()).coverPath, isNull);
      expect(
        await world.repo.fillMissingDetails(
          book.id,
          coverPath: 'Covers/${book.id}.jpg',
        ),
        isEmpty,
      );
      expect((await current()).coverPath, isNull);
    });

    test('a cleared author is not filled again, an untouched one is', () async {
      expect(await world.repo.fillMissingDetails(book.id, author: 'Frank'), {
        MissingDetail.author,
      });
      await editor.edit(book.id, const BookEdit(author: FieldChange(null)));
      expect(await world.repo.editedByUser(book.id), {MissingDetail.author});
      expect(
        await world.repo.fillMissingDetails(book.id, author: 'Other'),
        isEmpty,
      );
      expect((await current()).author, isNull);
    });

    test('a title edit alone does not stop enrichment', () async {
      await editor.edit(book.id, const BookEdit(title: 'Dune 2'));
      expect(await world.repo.fillMissingDetails(book.id, author: 'Frank'), {
        MissingDetail.author,
      });
    });
  });

  test('a linked book is edited and its remembered edits go with it', () async {
    final linked = await world.addLinkedBook('Story', 'content://d/a.m4b');
    await editor.edit(
      linked.id,
      BookEdit(
        title: 'Story 2',
        author: const FieldChange('Me'),
        cover: CoverChange.set(_png(20, 20)),
      ),
    );
    expect(await world.repo.referencedGrantUris(), {'content://d/a.m4b'});
    expect(world.fs.deleted, isEmpty);
    await world.repo.delete(linked.id);
    expect(await world.repo.editedByUser(linked.id), isEmpty);
    expect(
      await world.db
          .customSelect("SELECT key FROM settings WHERE key LIKE 'book.%'")
          .get(),
      isEmpty,
    );
  });
}
