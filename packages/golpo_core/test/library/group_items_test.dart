// Grouping items in a new folder and taking a move back (LIB-325).
@Timeout(Duration(seconds: 30))
library;

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  late LibraryDatabase db;
  late DriftLibraryRepository repo;
  late LibraryFolder folder;
  late Map<String, String> ids;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  /// The root holds the folder F (with x and y) and then the books a to d.
  setUp(() async {
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    folder = await repo.createFolder(title: 'F');
    ids = {'F': folder.id};
    for (final t in ['x', 'y']) {
      final book = await repo.createBook(
        NewBook(title: t, parentId: folder.id),
      );
      ids[t] = book.id;
    }
    for (final t in ['a', 'b', 'c', 'd']) {
      ids[t] = (await repo.createBook(NewBook(title: t))).id;
    }
  });
  tearDown(() => db.close());

  Matcher fails(LibraryErrorKind kind) =>
      throwsA(isA<LibraryException>().having((e) => e.kind, 'kind', kind));

  Future<List<String>> titles(String? parent) async => [
    for (final i in await repo.listChildren(parent)) i.title,
  ];

  /// Every row as it is stored, whole.
  Future<List<String>> snapshot() async => [
    for (final i in await (db.select(
      db.items,
    )..orderBy([(t) => OrderingTerm.asc(t.id)])).get())
      i.toString(),
  ];

  Future<({LibraryFolder folder, LibraryMoveUndo undo})> put(
    List<String> names, {
    String title = 'New folder',
    String? at,
    String? parentId,
    bool numberTitle = true,
  }) => repo.moveIntoNewFolder(
    [for (final n in names) ids[n]!],
    title: title,
    numberTitle: numberTitle,
    at: at == null ? null : ids[at],
    parentId: parentId,
  );

  group('into a new folder', () {
    for (final (names, at, root) in [
      (['c', 'a'], 'c', ['F', 'b', 'New folder', 'd']),
      (['a', 'c'], 'a', ['F', 'New folder', 'b', 'd']),
      (['b', 'F'], 'b', ['a', 'New folder', 'c', 'd']),
      // Without a target it takes the place of the first of them.
      (['d', 'b'], null, ['F', 'a', 'New folder', 'c']),
      // A book from another folder, dropped on: the other one's place counts.
      (['x', 'c'], 'x', ['F', 'a', 'b', 'New folder', 'd']),
      // Only items from elsewhere: the end.
      (['x'], null, ['F', 'a', 'b', 'c', 'd', 'New folder']),
    ]) {
      test('$names at $at: the place, the content and the undo', () async {
        final before = await snapshot();
        final made = await put(names, at: at);
        expect(await titles(null), root);
        expect(await titles(made.folder.id), names);
        expect(await repo.getItem(made.folder.id), made.folder);
        for (final parent in [null, made.folder.id, folder.id]) {
          final items = await repo.listChildren(parent);
          expect(
            [for (final i in items) i.sortOrder],
            [for (var i = 0; i < items.length; i++) i],
          );
        }
        await repo.undoMove(made.undo);
        expect(await snapshot(), before);
      });
    }

    test('a taken name gets the first free number', () async {
      expect((await put(['a'])).folder.title, 'New folder');
      expect((await put(['b'])).folder.title, 'New folder 2');
      await repo.createFolder(title: 'NEW FOLDER 3');
      expect((await put(['c'])).folder.title, 'New folder 4');
      // Inside a folder the names are its own.
      final inner = await put(['x'], parentId: folder.id);
      expect(inner.folder.title, 'New folder');
      expect(await titles(folder.id), ['New folder', 'y']);
    });

    test('a chosen name that is taken is refused, nothing changed', () async {
      final before = await snapshot();
      for (final names in [
        ['a'],
        ['a', 'F'],
      ]) {
        await expectLater(
          put(names, title: ' f ', numberTitle: false),
          fails(LibraryErrorKind.nameConflict),
        );
      }
      await expectLater(
        put(['a'], title: '  ', numberTitle: false),
        fails(LibraryErrorKind.invalidTitle),
      );
      expect(await snapshot(), before);
    });

    test('a folder cannot go into a new folder inside itself', () async {
      final before = await snapshot();
      await expectLater(
        put(['F'], parentId: folder.id),
        fails(LibraryErrorKind.cycle),
      );
      expect(await snapshot(), before);
    });

    for (final step in [
      'folder-inserted',
      'parent-updated',
      'target-reordered',
      'folder-placed',
    ]) {
      test('a failure after $step changes nothing', () async {
        final before = await snapshot();
        final crashing = DriftLibraryRepository(
          db,
          writeStepHook: (s) {
            if (s == step) throw StateError('boom');
          },
        );
        await expectLater(
          crashing.moveIntoNewFolder([ids['a']!, ids['x']!], title: 'N'),
          throwsStateError,
        );
        expect(await snapshot(), before);
      });
    }
  });

  test('a move into a folder is taken back', () async {
    final before = await snapshot();
    final undo = await repo.moveAll([ids['b']!], newParentId: folder.id);
    expect(await titles(folder.id), ['x', 'y', 'b']);
    await repo.undoMove(undo);
    expect(await snapshot(), before);
  });

  test('undo keeps what came since, and the created folder with it', () async {
    final made = await put(['a', 'b'], at: 'a');
    await repo.createBook(NewBook(title: 'late', parentId: made.folder.id));
    await repo.createBook(const NewBook(title: 'e'));
    await repo.undoMove(made.undo);
    expect(await titles(null), ['F', 'a', 'b', 'c', 'd', 'New folder', 'e']);
    expect(await titles(made.folder.id), ['late']);
  });

  test('undo after the created folder was renamed removes it', () async {
    final before = await snapshot();
    final made = await put(['a', 'b'], at: 'a');
    await repo.rename(made.folder.id, 'Together');
    await repo.undoMove(made.undo);
    expect(await snapshot(), before);
  });

  test('undo is refused whole when it no longer fits', () async {
    Future<void> refused(LibraryMoveUndo undo, LibraryErrorKind kind) async {
      final before = await snapshot();
      await expectLater(repo.undoMove(undo), fails(kind));
      expect(await snapshot(), before);
    }

    // One of the items went on to somewhere else.
    final moved = await put(['a', 'b']);
    await repo.move(ids['b']!);
    await refused(moved.undo, LibraryErrorKind.changedSince);
    // The folder an item came from is gone.
    final gone = await put(['x', 'c']);
    await repo.delete(folder.id);
    await refused(gone.undo, LibraryErrorKind.notFound);
    // Its former place has a folder of that name by now.
    final other = await repo.createFolder(title: 'Other');
    ids['Other'] = other.id;
    final named = await put(['Other', 'd']);
    await repo.createFolder(title: 'other');
    await refused(named.undo, LibraryErrorKind.nameConflict);
  });

  for (final step in ['parent-updated', 'folder-removed', 'order-restored']) {
    test('an undo that fails after $step changes nothing', () async {
      final made = await put(['a', 'x'], at: 'a');
      final before = await snapshot();
      final crashing = DriftLibraryRepository(
        db,
        writeStepHook: (s) {
          if (s == step) throw StateError('boom');
        },
      );
      await expectLater(crashing.undoMove(made.undo), throwsStateError);
      expect(await snapshot(), before);
    });
  }
}
