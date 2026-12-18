import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LibraryDatabase db;
  late DriftLibraryRepository repo;
  late DriftProgressStore store;
  var counter = 0;

  setUp(() {
    counter = 0;
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(
      db,
      idGenerator: () => 'id-${(++counter).toString().padLeft(5, '0')}',
    );
    store = DriftProgressStore(db);
  });
  tearDown(() => db.close());

  Future<LibraryBook> book(String title, {String? parentId}) => repo.createBook(
    NewBook(
      title: title,
      parentId: parentId,
      files: [NewBookFile(relativePath: '$title.mp3', durationMs: 3600000)],
    ),
  );

  Future<List<String>> titles(
    LibraryStatusFilter filter, {
    String? parentId,
    LibrarySort sort = LibrarySort.title,
    int offset = 0,
    int? limit,
  }) async => [
    for (final i in await repo.listChildrenSorted(
      parentId,
      sort,
      filter: filter,
      offset: offset,
      limit: limit,
    ))
      i.title,
  ];

  Future<void> seed() async {
    final started = await book('Started');
    await book('Fresh');
    final done = await book('Done');
    final zero = await book('Zero');
    await store.setPosition(started.id, 1440000);
    await store.flush();
    await store.setPosition(done.id, 3000000);
    await store.flush();
    await store.markFinished(done.id);
    await store.setPosition(zero.id, 0);
    await store.flush();
  }

  test('all lists everything', () async {
    await seed();
    expect(await titles(LibraryStatusFilter.all), [
      'Done',
      'Fresh',
      'Started',
      'Zero',
    ]);
  });

  test('in progress keeps started, unfinished books', () async {
    await seed();
    expect(await titles(LibraryStatusFilter.inProgress), ['Started']);
  });

  test('not started keeps books with no progress or a zero position', () async {
    await seed();
    expect(await titles(LibraryStatusFilter.notStarted), ['Fresh', 'Zero']);
  });

  test('finished keeps books marked finished', () async {
    await seed();
    expect(await titles(LibraryStatusFilter.finished), ['Done']);
  });

  test('folders stay listed and paging counts the filtered rows', () async {
    final folder = await repo.createFolder(title: 'Sci-fi');
    for (var i = 0; i < 5; i++) {
      final b = await book('Book $i');
      if (i.isEven) await store.setPosition(b.id, 1000);
    }
    await store.flush();
    expect(await titles(LibraryStatusFilter.inProgress), [
      'Sci-fi',
      'Book 0',
      'Book 2',
      'Book 4',
    ]);
    expect(await titles(LibraryStatusFilter.inProgress, offset: 2, limit: 2), [
      'Book 2',
      'Book 4',
    ]);
    expect(
      await titles(LibraryStatusFilter.inProgress, parentId: folder.id),
      isEmpty,
    );
  });

  test('the filter applies with every sort', () async {
    await seed();
    for (final sort in LibrarySort.values) {
      expect(await titles(LibraryStatusFilter.finished, sort: sort), [
        'Done',
      ], reason: sort.name);
    }
  });

  test('the watch emits again when progress changes', () async {
    final b = await book('Late');
    final stream = repo.watchChildrenSorted(
      null,
      LibrarySort.title,
      filter: LibraryStatusFilter.finished,
    );
    final seen = expectLater(
      stream.map((items) => items.length),
      emitsInOrder([0, 1]),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await store.markFinished(b.id);
    await seen;
  });

  test('the choice is stored and an unknown value falls back to all', () async {
    final pref = LibraryFilterPreference(DriftSettingsStore(db));
    expect(await pref.read(), LibraryStatusFilter.all);
    await pref.write(LibraryStatusFilter.finished);
    expect(await pref.read(), LibraryStatusFilter.finished);
    await DriftSettingsStore(db).setString(libraryFilterSettingKey, 'bogus');
    expect(await pref.read(), LibraryStatusFilter.all);
  });
}
