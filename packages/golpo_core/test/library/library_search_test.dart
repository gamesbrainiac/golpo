import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LibraryDatabase db;
  late DriftLibraryRepository repo;

  setUp(() {
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
  });
  tearDown(() => db.close());

  Future<LibraryBook> book(String title, {String? author, String? parent}) =>
      repo.createBook(NewBook(title: title, author: author, parentId: parent));

  Future<List<String>> found(String query) async => [
    for (final h in await repo.searchLibrary(query)) h.item.title,
  ];

  test(
    'matches title ignoring case and diacritics, with folder path',
    () async {
      final scifi = await repo.createFolder(title: 'Sci-fi');
      final classics = await repo.createFolder(
        title: 'Classics',
        parentId: scifi.id,
      );
      await book('Dune', parent: classics.id);
      await book('Emma');
      final hits = await repo.searchLibrary('DÜN');
      expect(hits.map((h) => h.item.title), ['Dune']);
      expect(hits.single.pathLabel, 'Sci-fi / Classics');
      expect(hits.single.folderPath, ['Sci-fi', 'Classics']);
      expect((await repo.searchLibrary('emma')).single.pathLabel, '');
    },
  );

  test('matches author and folder names', () async {
    await book('Dune', author: 'Frank Herbert');
    await book('Emma', author: 'Jane Austen');
    await repo.createFolder(title: 'Herbert collection');
    expect(await found('herbert'), ['Herbert collection', 'Dune']);
    expect(await found('Austén'), ['Emma']);
  });

  test('diacritics: precomposed, decomposed and stored', () async {
    await book('Café Noir'); // precomposed
    await book('Café Blanc'); // decomposed
    await book('Zoë', author: 'Rénee');
    expect(await found('cafe'), ['Cafe\u0301 Blanc', 'Caf\u00e9 Noir']);
    expect(await found('café'), hasLength(2));
    expect(await found('café'), hasLength(2));
    expect(await found('renee'), ['Zoë']);
    expect(await found('zoe'), ['Zoë']);
  });

  test('Bangla matches itself exactly and is not folded', () async {
    await book('পথের পাঁচালী', author: 'বিভূতিভূষণ');
    await book('আরণ্যক');
    await book('Pather Panchali');
    expect(await found('পথের'), ['পথের পাঁচালী']);
    expect(await found('পাঁচালী'), ['পথের পাঁচালী']);
    expect(await found('বিভূতি'), ['পথের পাঁচালী']);
    expect(await found('আরণ্যক'), ['আরণ্যক']);
    // A different base letter, or a dropped vowel sign, must not match.
    expect(await found('পাচালী'), isEmpty);
    expect(await found('প'), ['পথের পাঁচালী']);
    expect(await found('ব'), ['পথের পাঁচালী']);
    // Latin queries do not match Bangla and vice versa.
    expect(await found('pather'), ['Pather Panchali']);
  });

  test('blank query and no match return nothing', () async {
    await book('Dune');
    expect(await found(''), isEmpty);
    expect(await found('   '), isEmpty);
    expect(await found('zzz'), isEmpty);
  });

  test('percent and underscore are literal', () async {
    await book('100% Pure');
    await book('Dune');
    expect(await found('%'), ['100% Pure']);
    expect(await found('_'), isEmpty);
  });

  test('pages are stable and complete', () async {
    for (var i = 0; i < 25; i++) {
      await book('Dune ${i.toString().padLeft(2, '0')}');
    }
    final all = await found('dune');
    expect(all, hasLength(25));
    final pages = [
      for (var o = 0; o < 25; o += 10) ...[
        for (final h in await repo.searchLibrary('dune', offset: o, limit: 10))
          h.item.title,
      ],
    ];
    expect(pages, all);
  });

  test('editing the author or title updates search', () async {
    final b = await book('Dune', author: 'Frank Herbert');
    await repo.updateBookDetails(
      b.id,
      title: 'Arrakis',
      author: const FieldChange('Jané Austen'),
    );
    expect(await found('herbert'), isEmpty);
    expect(await found('jane'), ['Arrakis']);
    expect(await found('arrakis'), ['Arrakis']);
    await repo.updateBookDetails(b.id, author: const FieldChange(null));
    expect(await found('jane'), isEmpty);
  });

  test('fillMissingDetails makes a filled author searchable', () async {
    final b = await book('Dune');
    await repo.fillMissingDetails(b.id, author: 'Frank Herbért');
    expect(await found('herbert'), ['Dune']);
  });

  test('watchSearch emits again after a change', () async {
    await book('Dune');
    final stream = repo.watchSearch('dune');
    final events = <List<String>>[];
    final sub = stream.listen(
      (h) => events.add([for (final x in h) x.item.title]),
    );
    await pumpEventQueue();
    await book('Dune Messiah');
    await pumpEventQueue();
    await sub.cancel();
    expect(events.first, ['Dune']);
    expect(events.last, ['Dune', 'Dune Messiah']);
  });

  test('a library of 5000 books searches in one paged query', () async {
    await db.batch((b) {
      for (var i = 0; i < 5000; i++) {
        b.insert(
          db.items,
          ItemsCompanion.insert(
            id: 'id-$i',
            kind: ItemKind.book,
            title: 'Book $i',
            addedAt: DateTime.utc(2026),
            titleNormalized: Value(normalizeTitle('Book $i')),
          ),
        );
      }
    });
    final sw = Stopwatch()..start();
    final hits = await repo.searchLibrary('book 49', limit: 50);
    expect(hits, hasLength(50));
    expect(sw.elapsedMilliseconds, lessThan(budgetOf(1000)));
  });
}
