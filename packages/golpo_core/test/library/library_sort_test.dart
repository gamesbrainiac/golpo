import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LibraryDatabase db;
  late DriftLibraryRepository repo;
  var counter = 0;
  var clock = DateTime.utc(2026, 1, 1);

  setUp(() {
    counter = 0;
    clock = DateTime.utc(2026, 1, 1);
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(
      db,
      idGenerator: () => 'id-${(++counter).toString().padLeft(5, '0')}',
      clock: () => clock,
    );
  });
  tearDown(() => db.close());

  Future<List<String>> titles(LibrarySort sort) async => [
    for (final i in await repo.listChildrenSorted(null, sort)) i.title,
  ];

  Future<LibraryBook> book(String title, {String? author}) async {
    clock = clock.add(const Duration(minutes: 1));
    return repo.createBook(NewBook(title: title, author: author));
  }

  Future<void> played(LibraryBook b, int minute) => db
      .into(db.progress)
      .insert(
        ProgressCompanion.insert(
          bookId: b.id,
          lastPlayedAt: Value(DateTime.utc(2026, 2, 1, 0, minute)),
        ),
      );

  group('title', () {
    test('ignores case and diacritics, folders first', () async {
      await book('banana');
      await book('Émile');
      await book('Apple');
      await book('cherry');
      await repo.createFolder(title: 'Zebra folder');
      expect(await titles(LibrarySort.title), [
        'Zebra folder',
        'Apple',
        'banana',
        'cherry',
        'Émile',
      ]);
    });

    test('equal titles fall back to the exact title and the id', () async {
      await book('dune');
      await book('Dune');
      await book('Dune');
      final items = await repo.listChildrenSorted(null, LibrarySort.title);
      expect([for (final i in items) i.title], ['Dune', 'Dune', 'dune']);
      expect([for (final i in items) i.id].take(2), ['id-00002', 'id-00003']);
    });
  });

  group('author', () {
    test('orders by author then title, authorless last', () async {
      await book('Zeta', author: 'Ann');
      await book('Alpha', author: 'Ann');
      await book('Beta', author: 'bob');
      await book('Gamma');
      await book('Delta', author: 'Émile');
      await book('Epsilon', author: 'Édith');
      expect(await titles(LibrarySort.author), [
        'Alpha',
        'Zeta',
        'Beta',
        'Epsilon',
        'Delta',
        'Gamma',
      ]);
    });
  });

  group('recently played', () {
    test('latest first, never played after by title', () async {
      final old = await book('Old');
      final fresh = await book('New');
      await book('Unplayed b');
      await book('Unplayed a');
      await played(old, 1);
      await played(fresh, 2);
      expect(await titles(LibrarySort.recentlyPlayed), [
        'New',
        'Old',
        'Unplayed a',
        'Unplayed b',
      ]);
    });

    test('a book with progress but no play time counts as unplayed', () async {
      final a = await book('A');
      final b = await book('B');
      await db
          .into(db.progress)
          .insert(
            ProgressCompanion.insert(bookId: a.id, positionMs: const Value(5)),
          );
      await played(b, 1);
      expect(await titles(LibrarySort.recentlyPlayed), ['B', 'A']);
    });
  });

  group('recently added', () {
    test('newest first, equal times by title', () async {
      await book('First');
      await book('Second');
      await book('Third');
      expect(await titles(LibrarySort.recentlyAdded), [
        'Third',
        'Second',
        'First',
      ]);
      clock = DateTime.utc(2026, 6, 1);
      await repo.createBook(const NewBook(title: 'Same b'));
      await repo.createBook(const NewBook(title: 'Same a'));
      expect((await titles(LibrarySort.recentlyAdded)).take(2), [
        'Same a',
        'Same b',
      ]);
    });
  });

  group('manual', () {
    test('keeps the stored order, mixing folders and books', () async {
      await book('B');
      await repo.createFolder(title: 'F');
      await book('A');
      expect(await titles(LibrarySort.manual), ['B', 'F', 'A']);
      expect(await titles(LibrarySort.manual), [
        for (final i in await repo.listChildren(null)) i.title,
      ]);
    });
  });

  group('paging', () {
    for (final sort in LibrarySort.values) {
      test('pages of ${sort.name} join into the full list without repeats '
          'when keys tie', () async {
        // Many equal keys: same title, author, added time and play time.
        clock = DateTime.utc(2026, 3, 1);
        for (var i = 0; i < 37; i++) {
          final b = await repo.createBook(
            NewBook(title: i.isEven ? 'Same' : 'same', author: 'Ann'),
          );
          if (i.isEven) await played(b, 5);
        }
        await repo.createFolder(title: 'Folder');
        final all = [
          for (final i in await repo.listChildrenSorted(null, sort)) i.id,
        ];
        expect(all, hasLength(38));
        expect(all.toSet(), hasLength(38));
        final paged = <String>[];
        for (var offset = 0; ; offset += 8) {
          final page = await repo.listChildrenSorted(
            null,
            sort,
            offset: offset,
            limit: 8,
          );
          if (page.isEmpty) break;
          paged.addAll([for (final i in page) i.id]);
        }
        expect(paged, all);
        expect(
          await repo.listChildrenSorted(null, sort, offset: 99, limit: 8),
          isEmpty,
        );
      });
    }
  });

  group('watch', () {
    test('re-emits when a book is played', () async {
      await book('A');
      final b = await book('B');
      final emissions = <List<String>>[];
      final sub = repo
          .watchChildrenSorted(null, LibrarySort.recentlyPlayed)
          .listen((items) => emissions.add([for (final i in items) i.title]));
      await pumpUntil(() => emissions.isNotEmpty);
      await played(b, 1);
      await pumpUntil(() => emissions.length >= 2);
      await sub.cancel();
      expect(emissions.first, ['A', 'B']);
      expect(emissions.last, ['B', 'A']);
    });
  });

  test('5,000 books: a level is read through the parent index', () async {
    await db.batch((b) {
      for (var i = 0; i < 5000; i++) {
        b.customStatement(
          'INSERT INTO items (id, kind, parent_id, sort_order, title, '
          'title_normalized, added_at) VALUES (?, ?, NULL, ?, ?, ?, ?)',
          ['b$i', 'book', i, 'Book $i', 'book $i', 1700000000 + i],
        );
      }
    });
    final plan = await db
        .customSelect(
          'EXPLAIN QUERY PLAN SELECT i.* FROM items i '
          'LEFT JOIN progress p ON p.book_id = i.id '
          "WHERE i.parent_id IS ?1 ORDER BY i.kind = 'book', "
          'i.title_normalized, i.title, i.id LIMIT 50',
          variables: const [Variable<String>(null)],
        )
        .get();
    final text = plan.map((r) => r.data['detail']).join('\n');
    expect(text, contains('USING INDEX'));
    expect(text, isNot(contains('SCAN i')));
    for (final sort in LibrarySort.values) {
      expect(
        await repo.listChildrenSorted(null, sort, limit: 50),
        hasLength(50),
      );
    }
  });

  group('persisted choice', () {
    test('defaults to manual and survives reopening the database', () async {
      final dir = Directory.systemTemp.createTempSync('golpo_sort_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/library.sqlite');

      var opened = LibraryDatabase(NativeDatabase(file));
      var pref = LibrarySortPreference(DriftSettingsStore(opened));
      expect(await pref.read(), LibrarySort.manual);
      await pref.write(LibrarySort.author);
      expect(await pref.read(), LibrarySort.author);
      await opened.close();

      opened = LibraryDatabase(NativeDatabase(file));
      pref = LibrarySortPreference(DriftSettingsStore(opened));
      expect(await pref.read(), LibrarySort.author);
      await opened.close();
    });

    test('an unknown stored value falls back to the default', () async {
      final store = DriftSettingsStore(db);
      await store.setString(librarySortSettingKey, 'by-colour');
      expect(await LibrarySortPreference(store).read(), defaultLibrarySort);
    });

    test('watch emits the new choice', () async {
      final pref = LibrarySortPreference(DriftSettingsStore(db));
      final seen = <LibrarySort>[];
      final sub = pref.watch().listen(seen.add);
      await pumpUntil(() => seen.isNotEmpty);
      await pref.write(LibrarySort.title);
      await pumpUntil(() => seen.contains(LibrarySort.title));
      await sub.cancel();
      expect(seen.first, LibrarySort.manual);
    });
  });
}

/// Yields to the event loop until [done] holds.
Future<void> pumpUntil(bool Function() done) async {
  while (!done()) {
    await Future<void>.delayed(Duration.zero);
  }
}
