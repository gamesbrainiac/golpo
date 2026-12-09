import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  late LibraryDatabase db;
  late DriftLibraryRepository repo;
  var counter = 0;

  String nextId() => 'id-${(++counter).toString().padLeft(4, '0')}';

  setUp(() {
    counter = 0;
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db, idGenerator: nextId);
  });
  tearDown(() => db.close());

  Future<List<String>> titles(String? parent) async => [
    for (final i in await repo.listChildren(parent)) i.title,
  ];

  Future<List<int>> orders(String? parent) async => [
    for (final i in await repo.listChildren(parent)) i.sortOrder,
  ];

  group('uuid', () {
    test('generateUuidV4 makes version 4 variant 1 ids', () {
      final id = generateUuidV4();
      expect(
        id,
        matches(
          RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-'
            r'[0-9a-f]{12}$',
          ),
        ),
      );
      expect(generateUuidV4(), isNot(id));
    });

    test('default repository ids are UUIDs', () async {
      final plain = DriftLibraryRepository(db);
      final book = await plain.createBook(const NewBook(title: 'A'));
      expect(book.id, hasLength(36));
    });
  });

  group('normalizeTitle', () {
    test('lower-cases, strips diacritics and collapses whitespace', () {
      expect(normalizeTitle('  Les  Misérables '), 'les miserables');
      expect(normalizeTitle('Æsop\'s Fables'), 'aesop\'s fables');
      expect(normalizeTitle('Dvořák – Čapek'), 'dvorak – capek');
      expect(normalizeTitle('Straße'), 'strasse');
      expect(normalizeTitle('école'), 'ecole');
      expect(normalizeTitle('Привет'), 'привет');
    });

    test('is stored on write for books, folders and renames', () async {
      final book = await repo.createBook(const NewBook(title: 'Éloge'));
      final folder = await repo.createFolder(title: 'Zürich');
      Future<String> stored(String id) async => (await (db.select(
        db.items,
      )..where((t) => t.id.equals(id))).getSingle()).titleNormalized;
      expect(await stored(book.id), 'eloge');
      expect(await stored(folder.id), 'zurich');
      await repo.rename(book.id, 'Ça Va');
      expect(await stored(book.id), 'ca va');
    });
  });

  group('create and read', () {
    test('book round trip with files and chapters', () async {
      final folder = await repo.createFolder(title: 'Fiction');
      final created = await repo.createBook(
        NewBook(
          title: ' Dune ',
          parentId: folder.id,
          author: 'Herbert',
          coverPath: 'Covers/x.jpg',
          sourceId: 'import',
          sourceUrl: 'https://example.test/dune',
          contentHash: 'abc',
          files: const [
            NewBookFile(relativePath: 'a.mp3', durationMs: 10, sizeBytes: 5),
            NewBookFile(relativePath: 'b.mp3', durationMs: 20, sizeBytes: 6),
          ],
          chapters: const [
            NewBookChapter(title: 'One', startMs: 0, endMs: 10),
            NewBookChapter(title: 'Two', startMs: 10, endMs: 30),
          ],
        ),
      );
      expect(created.title, 'Dune');
      final details = (await repo.getBook(created.id))!;
      expect(details.book, created);
      expect(details.book.author, 'Herbert');
      expect(
        [for (final f in details.files) f.relativePath],
        ['a.mp3', 'b.mp3'],
      );
      expect(details.files[1].durationMs, 20);
      expect(details.files[1].index, 1);
      expect([for (final c in details.chapters) c.title], ['One', 'Two']);
      expect(details.chapters[1].endMs, 30);
      expect(await repo.getItem(created.id), created);
      expect(await repo.getBook(folder.id), isNull);
      expect(await repo.getItem('missing'), isNull);
    });

    test('pre-assigned book id is used; duplicates are rejected', () async {
      final book = await repo.createBook(
        const NewBook(id: 'fixed', title: 'A'),
      );
      expect(book.id, 'fixed');
      await expectLater(
        repo.createBook(const NewBook(id: 'fixed', title: 'B')),
        throwsA(
          isA<LibraryException>().having(
            (e) => e.kind,
            'kind',
            LibraryErrorKind.duplicateId,
          ),
        ),
      );
      expect(await titles(null), ['A']);
    });

    test('rejects empty titles and bad parents', () async {
      final book = await repo.createBook(const NewBook(title: 'A'));
      Matcher kind(LibraryErrorKind k) =>
          throwsA(isA<LibraryException>().having((e) => e.kind, 'kind', k));
      await expectLater(
        repo.createFolder(title: '  '),
        kind(LibraryErrorKind.invalidTitle),
      );
      await expectLater(
        repo.createFolder(title: 'F', parentId: 'nope'),
        kind(LibraryErrorKind.notFound),
      );
      await expectLater(
        repo.createFolder(title: 'F', parentId: book.id),
        kind(LibraryErrorKind.notAFolder),
      );
      await expectLater(
        repo.rename('nope', 'x'),
        kind(LibraryErrorKind.notFound),
      );
      await expectLater(repo.delete('nope'), kind(LibraryErrorKind.notFound));
    });

    test(
      'children are listed in creation order at root and in folders',
      () async {
        final folder = await repo.createFolder(title: 'F');
        await repo.createBook(const NewBook(title: 'b1'));
        await repo.createBook(NewBook(title: 'in1', parentId: folder.id));
        await repo.createBook(NewBook(title: 'in2', parentId: folder.id));
        expect(await titles(null), ['F', 'b1']);
        expect(await orders(null), [0, 1]);
        expect(await titles(folder.id), ['in1', 'in2']);
        expect(await orders(folder.id), [0, 1]);
      },
    );

    test('watchChildren emits after changes', () async {
      final seen = <List<String>>[];
      final sub = repo
          .watchChildren(null)
          .listen((items) => seen.add([for (final i in items) i.title]));
      await pumpEventQueue();
      await repo.createFolder(title: 'F');
      await pumpEventQueue();
      await repo.createBook(const NewBook(title: 'B'));
      await pumpEventQueue();
      await sub.cancel();
      expect(seen.first, isEmpty);
      expect(seen.last, ['F', 'B']);
    });
  });

  group('rename', () {
    test('keeps the id and the position', () async {
      final a = await repo.createBook(const NewBook(title: 'a'));
      await repo.createBook(const NewBook(title: 'b'));
      await repo.rename(a.id, 'z');
      final after = (await repo.getItem(a.id))!;
      expect(after.id, a.id);
      expect(after.title, 'z');
      expect(after.sortOrder, 0);
    });
  });

  group('move', () {
    late LibraryFolder f1;
    late LibraryFolder f2;
    late LibraryBook a;
    late LibraryBook b;
    late LibraryBook c;

    setUp(() async {
      f1 = await repo.createFolder(title: 'f1');
      f2 = await repo.createFolder(title: 'f2');
      a = await repo.createBook(NewBook(title: 'a', parentId: f1.id));
      b = await repo.createBook(NewBook(title: 'b', parentId: f1.id));
      c = await repo.createBook(NewBook(title: 'c', parentId: f1.id));
    });

    test('appends in the new folder and closes the gap', () async {
      await repo.move(b.id, newParentId: f2.id);
      expect(await titles(f1.id), ['a', 'c']);
      expect(await orders(f1.id), [0, 1]);
      expect(await titles(f2.id), ['b']);
      expect((await repo.getItem(b.id))!.parentId, f2.id);
    });

    test('inserts at an index, clamped', () async {
      await repo.move(c.id, newParentId: f2.id);
      await repo.move(a.id, newParentId: f2.id, index: 0);
      expect(await titles(f2.id), ['a', 'c']);
      await repo.move(b.id, newParentId: f2.id, index: 99);
      expect(await titles(f2.id), ['a', 'c', 'b']);
      expect(await orders(f2.id), [0, 1, 2]);
    });

    test('moves to the root', () async {
      await repo.move(a.id);
      expect(await titles(null), ['f1', 'f2', 'a']);
      expect(await orders(null), [0, 1, 2]);
    });

    test('moves within the same folder', () async {
      await repo.move(c.id, newParentId: f1.id, index: 0);
      expect(await titles(f1.id), ['c', 'a', 'b']);
      expect(await orders(f1.id), [0, 1, 2]);
    });

    test('keeps identity, progress and parts', () async {
      final book = await repo.createBook(
        const NewBook(
          title: 'x',
          files: [NewBookFile(relativePath: 'p.mp3')],
        ),
      );
      await db
          .into(db.progress)
          .insert(
            ProgressCompanion.insert(
              bookId: book.id,
              positionMs: const Value(42),
            ),
          );
      await repo.rename(book.id, 'y');
      await repo.move(book.id, newParentId: f2.id);
      expect((await repo.getItem(book.id))!.id, book.id);
      final row = await (db.select(db.progress)).getSingle();
      expect(row.positionMs, 42);
      expect((await repo.getBook(book.id))!.files, hasLength(1));
    });

    test('rejects a folder into itself or a descendant', () async {
      final child = await repo.createFolder(title: 'child', parentId: f1.id);
      final grand = await repo.createFolder(title: 'grand', parentId: child.id);
      Matcher cycle() => throwsA(
        isA<LibraryException>().having(
          (e) => e.kind,
          'kind',
          LibraryErrorKind.cycle,
        ),
      );
      await expectLater(repo.move(f1.id, newParentId: f1.id), cycle());
      await expectLater(repo.move(f1.id, newParentId: child.id), cycle());
      await expectLater(repo.move(f1.id, newParentId: grand.id), cycle());
      expect((await repo.getItem(f1.id))!.parentId, isNull);
      expect(await titles(null), ['f1', 'f2']);
      // Moving a folder into a sibling is fine.
      await repo.move(f2.id, newParentId: grand.id);
      expect((await repo.getItem(f2.id))!.parentId, grand.id);
    });

    test('rejects moving into a book or a missing folder', () async {
      await expectLater(
        repo.move(a.id, newParentId: b.id),
        throwsA(
          isA<LibraryException>().having(
            (e) => e.kind,
            'kind',
            LibraryErrorKind.notAFolder,
          ),
        ),
      );
      await expectLater(
        repo.move(a.id, newParentId: 'nope'),
        throwsA(isA<LibraryException>()),
      );
      expect(await titles(f1.id), ['a', 'b', 'c']);
    });
  });

  group('reorder', () {
    test('rewrites positions', () async {
      final a = await repo.createBook(const NewBook(title: 'a'));
      final b = await repo.createBook(const NewBook(title: 'b'));
      final c = await repo.createBook(const NewBook(title: 'c'));
      await repo.reorder(null, [c.id, a.id, b.id]);
      expect(await titles(null), ['c', 'a', 'b']);
      expect(await orders(null), [0, 1, 2]);
    });

    test('rejects missing, extra or duplicate ids', () async {
      final a = await repo.createBook(const NewBook(title: 'a'));
      final b = await repo.createBook(const NewBook(title: 'b'));
      for (final bad in [
        [a.id],
        [a.id, b.id, 'x'],
        [a.id, a.id],
      ]) {
        await expectLater(
          repo.reorder(null, bad),
          throwsA(
            isA<LibraryException>().having(
              (e) => e.kind,
              'kind',
              LibraryErrorKind.invalidOrder,
            ),
          ),
        );
      }
      expect(await titles(null), ['a', 'b']);
    });
  });

  group('delete', () {
    test('closes up the siblings', () async {
      await repo.createBook(const NewBook(title: 'a'));
      final b = await repo.createBook(const NewBook(title: 'b'));
      await repo.createBook(const NewBook(title: 'c'));
      await repo.delete(b.id);
      expect(await titles(null), ['a', 'c']);
      expect(await orders(null), [0, 1]);
    });

    test('cascades through folders, files, chapters and progress', () async {
      final f = await repo.createFolder(title: 'f');
      final sub = await repo.createFolder(title: 'sub', parentId: f.id);
      final book = await repo.createBook(
        NewBook(
          title: 'deep',
          parentId: sub.id,
          files: const [NewBookFile(relativePath: 'p.mp3')],
          chapters: const [NewBookChapter(title: 'c', startMs: 0, endMs: 1)],
        ),
      );
      await db
          .into(db.progress)
          .insert(ProgressCompanion.insert(bookId: book.id));
      final keep = await repo.createBook(const NewBook(title: 'keep'));
      await repo.delete(f.id);
      expect(await db.select(db.items).get(), hasLength(1));
      expect(await db.select(db.bookParts).get(), isEmpty);
      expect(await db.select(db.chapters).get(), isEmpty);
      expect(await db.select(db.progress).get(), isEmpty);
      expect((await repo.listChildren(null)).single.id, keep.id);
      expect(await orders(null), [0]);
    });
  });

  group('crash mid-transaction', () {
    Future<Map<String, Object?>> snapshot() async => {
      'items': [
        for (final i in await db.select(db.items).get())
          '${i.id}|${i.parentId}|${i.sortOrder}|${i.title}',
      ],
      'parts': (await db.select(db.bookParts).get()).length,
      'chapters': (await db.select(db.chapters).get()).length,
    };

    DriftLibraryRepository crashingAt(String step) => DriftLibraryRepository(
      db,
      idGenerator: nextId,
      writeStepHook: (s) {
        if (s == step) throw StateError('simulated crash after $s');
      },
    );

    const book = NewBook(
      title: 'Doomed',
      files: [NewBookFile(relativePath: 'a.mp3')],
      chapters: [NewBookChapter(title: 'c', startMs: 0, endMs: 1)],
    );

    for (final step in ['book-inserted', 'files-inserted']) {
      test('createBook crashing after $step leaves no partial book', () async {
        await repo.createBook(const NewBook(title: 'existing'));
        final before = await snapshot();
        await expectLater(
          crashingAt(step).createBook(book),
          throwsA(isA<StateError>()),
        );
        expect(await snapshot(), before);
        expect(await titles(null), ['existing']);
      });
    }

    test(
      'move crashing between parent update and reorder rolls back',
      () async {
        final f = await repo.createFolder(title: 'f');
        final a = await repo.createBook(const NewBook(title: 'a'));
        await repo.createBook(const NewBook(title: 'b'));
        final before = await snapshot();
        await expectLater(
          crashingAt('parent-updated').move(a.id, newParentId: f.id),
          throwsA(isA<StateError>()),
        );
        expect(await snapshot(), before);
        expect(await titles(null), ['f', 'a', 'b']);
        expect(await orders(null), [0, 1, 2]);
      },
    );

    test('delete crashing before the gap closes keeps the item', () async {
      final a = await repo.createBook(const NewBook(title: 'a'));
      await repo.createBook(const NewBook(title: 'b'));
      final before = await snapshot();
      await expectLater(
        crashingAt('item-deleted').delete(a.id),
        throwsA(isA<StateError>()),
      );
      expect(await snapshot(), before);
    });

    test('a failing statement rolls back too', () async {
      await repo.createBook(const NewBook(title: 'existing'));
      final before = await snapshot();
      // Every id is the same, so the second file collides with the first
      // after the book and the first file were already written.
      final colliding = DriftLibraryRepository(db, idGenerator: () => 'same');
      await expectLater(
        colliding.createBook(
          const NewBook(
            title: 'x',
            files: [
              NewBookFile(relativePath: 'a'),
              NewBookFile(relativePath: 'b'),
            ],
          ),
        ),
        throwsA(isA<Object>()),
      );
      expect(await snapshot(), before);
    });
  });

  group('restart', () {
    test('a file-backed library reads back identically after reopen', () async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final dir = await Directory.systemTemp.createTemp('golpo_lib_');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/library.sqlite');

      final first = LibraryDatabase(NativeDatabase(file));
      final r1 = DriftLibraryRepository(first);
      final folder = await r1.createFolder(title: 'Series');
      final inner = await r1.createFolder(title: 'Inner', parentId: folder.id);
      final x = await r1.createBook(
        NewBook(
          title: 'X',
          parentId: folder.id,
          files: const [NewBookFile(relativePath: 'x.mp3', durationMs: 7)],
          chapters: const [NewBookChapter(title: 'c', startMs: 0, endMs: 7)],
        ),
      );
      final y = await r1.createBook(NewBook(title: 'Y', parentId: folder.id));
      await r1.rename(x.id, 'Renamed X');
      await r1.reorder(folder.id, [y.id, inner.id, x.id]);
      final expected = await r1.listChildren(folder.id);
      final expectedDetails = await r1.getBook(x.id);
      await first.close();

      final second = LibraryDatabase(NativeDatabase(file));
      addTearDown(second.close);
      final r2 = DriftLibraryRepository(second);
      expect(await r2.listChildren(folder.id), expected);
      expect([for (final i in expected) i.title], ['Y', 'Inner', 'Renamed X']);
      final details = (await r2.getBook(x.id))!;
      expect(details.book, expectedDetails!.book);
      expect(details.files.single.durationMs, 7);
      expect(details.chapters.single.title, 'c');
    });
  });
}
