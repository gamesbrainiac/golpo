import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  late LibraryDatabase db;
  late DriftLibraryRepository repo;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  setUp(() {
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
  });
  tearDown(() => db.close());

  Matcher fails(LibraryErrorKind kind) =>
      throwsA(isA<LibraryException>().having((e) => e.kind, 'kind', kind));

  Future<List<String>> titles(String? parent) async => [
    for (final i in await repo.listChildren(parent)) i.title,
  ];

  Future<List<String>> snapshot() async => [
    for (final i in await db.select(db.items).get())
      '${i.id}|${i.parentId}|${i.sortOrder}',
  ];

  group('folder name conflicts', () {
    test(
      'same, differently cased, accented or padded names conflict',
      () async {
        await repo.createFolder(title: 'Sci-fi');
        for (final name in ['Sci-fi', 'SCI-FI', '  sci-fi  ']) {
          await expectLater(
            repo.createFolder(title: name),
            fails(LibraryErrorKind.nameConflict),
          );
        }
        await repo.createFolder(title: 'Café');
        await expectLater(
          repo.createFolder(title: 'cafe'),
          fails(LibraryErrorKind.nameConflict),
        );
        await expectLater(
          repo.createFolder(title: 'Café'),
          fails(LibraryErrorKind.nameConflict),
        );
        expect(await titles(null), ['Sci-fi', 'Café']);
      },
    );

    test('the same name is fine under another parent and for books', () async {
      final a = await repo.createFolder(title: 'A');
      final b = await repo.createFolder(title: 'B');
      await repo.createFolder(title: 'Series', parentId: a.id);
      await repo.createFolder(title: 'Series', parentId: b.id);
      await repo.createBook(const NewBook(title: 'Series'));
      await repo.createFolder(title: 'Series');
      await repo.createBook(const NewBook(title: 'Series'));
      expect(await titles(null), ['A', 'B', 'Series', 'Series', 'Series']);
    });

    test('rename rejects a sibling name but allows its own', () async {
      final a = await repo.createFolder(title: 'A');
      await repo.createFolder(title: 'B');
      await expectLater(
        repo.rename(a.id, ' b '),
        fails(LibraryErrorKind.nameConflict),
      );
      await repo.rename(a.id, 'a');
      await repo.rename(a.id, 'Á');
      expect(await titles(null), ['Á', 'B']);
    });

    test('empty, blank and over-long names are rejected', () async {
      final f = await repo.createFolder(title: 'F');
      for (final name in ['', '   ', '\n\t']) {
        await expectLater(
          repo.createFolder(title: name),
          fails(LibraryErrorKind.invalidTitle),
        );
        await expectLater(
          repo.rename(f.id, name),
          fails(LibraryErrorKind.invalidTitle),
        );
      }
      final long = 'x' * (maxFolderNameLength + 1);
      await expectLater(
        repo.createFolder(title: long),
        fails(LibraryErrorKind.nameTooLong),
      );
      await expectLater(
        repo.rename(f.id, long),
        fails(LibraryErrorKind.nameTooLong),
      );
      await repo.createFolder(title: 'x' * maxFolderNameLength);
      expect(await titles(null), hasLength(2));
    });

    test('concurrent creates of one name: exactly one wins', () async {
      final results = await Future.wait([
        for (var i = 0; i < 5; i++)
          repo
              .createFolder(title: 'Race')
              .then<Object>((v) => v, onError: (Object e) => e),
      ]);
      expect(results.whereType<LibraryFolder>(), hasLength(1));
      expect(
        results.whereType<LibraryException>().map((e) => e.kind),
        everyElement(LibraryErrorKind.nameConflict),
      );
      expect(await titles(null), ['Race']);
    });

    test('moving a folder into a folder with that name is refused', () async {
      final dest = await repo.createFolder(title: 'Dest');
      await repo.createFolder(title: 'Same', parentId: dest.id);
      final other = await repo.createFolder(title: 'same');
      await expectLater(
        repo.move(other.id, newParentId: dest.id),
        fails(LibraryErrorKind.nameConflict),
      );
      // A book of that name may move in.
      final book = await repo.createBook(const NewBook(title: 'Same'));
      await repo.move(book.id, newParentId: dest.id);
      expect(await titles(dest.id), ['Same', 'Same']);
    });
  });

  group('move', () {
    test('cycles are refused at any depth', () async {
      final top = await repo.createFolder(title: 'f0');
      var parent = top;
      final chain = [top];
      for (var i = 1; i <= 60; i++) {
        parent = await repo.createFolder(title: 'f$i', parentId: parent.id);
        chain.add(parent);
      }
      for (final target in [chain[1], chain[30], chain.last]) {
        await expectLater(
          repo.move(top.id, newParentId: target.id),
          fails(LibraryErrorKind.cycle),
        );
      }
      await expectLater(
        repo.move(chain[10].id, newParentId: chain[10].id),
        fails(LibraryErrorKind.cycle),
      );
      await expectLater(
        repo.move(chain[10].id, newParentId: chain[59].id),
        fails(LibraryErrorKind.cycle),
      );
      // Moving a deep folder to the root is fine.
      await repo.move(chain[59].id);
      expect((await repo.getItem(chain[59].id))!.parentId, isNull);
    });

    test('there is no nesting limit', () async {
      LibraryFolder? parent;
      for (var i = 0; i < 300; i++) {
        parent = await repo.createFolder(title: 'd$i', parentId: parent?.id);
      }
      final book = await repo.createBook(const NewBook(title: 'b'));
      await repo.move(book.id, newParentId: parent!.id);
      expect((await repo.getItem(book.id))!.parentId, parent.id);
    });

    test('moving to a position and to the root', () async {
      final f = await repo.createFolder(title: 'f');
      final a = await repo.createBook(const NewBook(title: 'a'));
      final b = await repo.createBook(const NewBook(title: 'b'));
      await repo.move(a.id, newParentId: f.id);
      await repo.move(b.id, newParentId: f.id, index: 0);
      expect(await titles(f.id), ['b', 'a']);
      await repo.move(a.id, index: 0);
      expect(await titles(null), ['a', 'f']);
      expect(await titles(f.id), ['b']);
    });

    test('moving to the place it already holds writes nothing', () async {
      final a = await repo.createBook(const NewBook(title: 'a'));
      await repo.createBook(const NewBook(title: 'b'));
      var steps = 0;
      final counting = DriftLibraryRepository(
        db,
        writeStepHook: (_) => steps++,
      );
      await counting.move(a.id, index: 0);
      await counting.moveAll([a.id], index: 0);
      await counting.moveAll([]);
      expect(steps, 0);
      await counting.move(a.id);
      expect(steps, greaterThan(0));
      expect(await titles(null), ['b', 'a']);
    });

    test('progress, ids and file paths are untouched', () async {
      final f = await repo.createFolder(title: 'f');
      final book = await repo.createBook(
        const NewBook(
          title: 'b',
          files: [NewBookFile(relativePath: 'one.mp3', durationMs: 9)],
        ),
      );
      await db
          .into(db.progress)
          .insert(
            ProgressCompanion.insert(
              bookId: book.id,
              positionMs: const Value(77),
            ),
          );
      final before = await repo.getBook(book.id);
      await repo.move(book.id, newParentId: f.id);
      final after = await repo.getBook(book.id);
      expect(after!.book.id, book.id);
      expect(after.files.map((x) => x.relativePath), ['one.mp3']);
      expect(after.files.single.id, before!.files.single.id);
      expect((await db.select(db.progress).getSingle()).positionMs, 77);
    });
  });

  group('moveAll', () {
    test('moves several items together in the given order', () async {
      final f = await repo.createFolder(title: 'f');
      final a = await repo.createBook(const NewBook(title: 'a'));
      final b = await repo.createBook(const NewBook(title: 'b'));
      final c = await repo.createBook(const NewBook(title: 'c'));
      final x = await repo.createBook(NewBook(title: 'x', parentId: f.id));
      await repo.moveAll([c.id, a.id, c.id], newParentId: f.id, index: 0);
      expect(await titles(f.id), ['c', 'a', 'x']);
      expect(await titles(null), ['f', 'b']);
      expect(
        [for (final i in await repo.listChildren(null)) i.sortOrder],
        [0, 1],
      );
      await repo.moveAll([b.id, x.id]);
      expect(await titles(null), ['f', 'b', 'x']);
      expect(await titles(f.id), ['c', 'a']);
    });

    test('is all or nothing when one item is refused', () async {
      final f = await repo.createFolder(title: 'f');
      final g = await repo.createFolder(title: 'g', parentId: f.id);
      final a = await repo.createBook(const NewBook(title: 'a'));
      final before = await snapshot();
      await expectLater(
        repo.moveAll([a.id, f.id], newParentId: g.id),
        fails(LibraryErrorKind.cycle),
      );
      await expectLater(
        repo.moveAll([a.id, 'missing'], newParentId: g.id),
        fails(LibraryErrorKind.notFound),
      );
      expect(await snapshot(), before);
    });

    test('two moved folders with one name conflict', () async {
      final dest = await repo.createFolder(title: 'dest');
      final x = await repo.createFolder(title: 'X');
      final other = await repo.createFolder(title: 'y');
      final inner = await repo.createFolder(title: 'x', parentId: other.id);
      await expectLater(
        repo.moveAll([x.id, inner.id], newParentId: dest.id),
        fails(LibraryErrorKind.nameConflict),
      );
      expect(await titles(dest.id), isEmpty);
    });

    for (final step in ['parent-updated', 'target-reordered']) {
      test('a failure after $step rolls everything back', () async {
        final f = await repo.createFolder(title: 'f');
        final a = await repo.createBook(const NewBook(title: 'a'));
        final b = await repo.createBook(const NewBook(title: 'b'));
        await repo.createBook(const NewBook(title: 'c'));
        final before = await snapshot();
        final crashing = DriftLibraryRepository(
          db,
          writeStepHook: (s) {
            if (s == step) throw StateError('boom');
          },
        );
        await expectLater(
          crashing.moveAll([a.id, b.id], newParentId: f.id),
          throwsStateError,
        );
        expect(await snapshot(), before);
        expect(await titles(null), ['f', 'a', 'b', 'c']);
      });
    }
  });

  group('reorder', () {
    test('order persists across reopening a file database', () async {
      final dir = Directory.systemTemp.createTempSync('golpo_reorder_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/lib.sqlite');
      var d = LibraryDatabase(NativeDatabase(file));
      var r = DriftLibraryRepository(d);
      final folder = await r.createFolder(title: 'F');
      final ids = [
        for (final t in ['a', 'b', 'c'])
          (await r.createBook(NewBook(title: t, parentId: folder.id))).id,
      ];
      await r.reorder(folder.id, [ids[2], ids[0], ids[1]]);
      await d.close();
      d = LibraryDatabase(NativeDatabase(file));
      r = DriftLibraryRepository(d);
      expect(
        [for (final i in await r.listChildren(folder.id)) i.title],
        ['c', 'a', 'b'],
      );
      await d.close();
    });

    test('manual order does not depend on titles', () async {
      final a = await repo.createBook(const NewBook(title: 'a'));
      final b = await repo.createBook(const NewBook(title: 'b'));
      await repo.reorder(null, [b.id, a.id]);
      await repo.rename(b.id, 'zzz');
      expect(await titles(null), ['zzz', 'a']);
    });

    test('5,000 items reorder within a generous bound', () async {
      const n = 5000;
      final ids = <String>[];
      await db.batch((batch) {
        for (var i = 0; i < n; i++) {
          ids.add('id$i');
          batch.insert(
            db.items,
            ItemsCompanion.insert(
              id: 'id$i',
              kind: ItemKind.book,
              title: 'b$i',
              addedAt: DateTime(2026),
              sortOrder: Value(i),
              titleNormalized: Value('b$i'),
            ),
          );
        }
      });
      final sw = Stopwatch()..start();
      await repo.reorder(null, ids.reversed.toList());
      sw.stop();
      expect(sw.elapsed, lessThan(budget(const Duration(seconds: 30))));
      expect((await repo.listChildren(null)).first.id, 'id${n - 1}');
    });
  });

  group('next and previous book', () {
    test('follow display order, skip folders, stay in the folder', () async {
      final f1 = await repo.createFolder(title: 'f1');
      final f2 = await repo.createFolder(title: 'f2');
      final a = await repo.createBook(NewBook(title: 'a', parentId: f1.id));
      final sub = await repo.createFolder(title: 'sub', parentId: f1.id);
      final b = await repo.createBook(NewBook(title: 'b', parentId: f1.id));
      final c = await repo.createBook(NewBook(title: 'c', parentId: f2.id));
      expect(await repo.nextBookAfter(a.id), b.id);
      expect(await repo.previousBookBefore(b.id), a.id);
      expect(await repo.previousBookBefore(a.id), isNull);
      // End of a folder: stop, do not continue into another folder.
      expect(await repo.nextBookAfter(b.id), isNull);
      expect(await repo.nextBookAfter(c.id), isNull);
      expect(await repo.nextBookAfter('nope'), isNull);
      expect(await repo.nextBookAfter(f1.id), isNull);
      // A manual reorder changes the answer; a move changes the folder.
      await repo.reorder(f1.id, [b.id, sub.id, a.id]);
      expect(await repo.nextBookAfter(b.id), a.id);
      expect(await repo.nextBookAfter(a.id), isNull);
      await repo.move(c.id, newParentId: f1.id, index: 1);
      expect(await repo.nextBookAfter(b.id), c.id);
      expect(await repo.previousBookBefore(a.id), c.id);
    });
  });
}
