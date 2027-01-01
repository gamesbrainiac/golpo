import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

const _bookA = '3f2b8a52-5a0e-4b8e-9d3a-0c1a1f6f0001';
const _bookB = '3f2b8a52-5a0e-4b8e-9d3a-0c1a1f6f0002';
const _folder = '3f2b8a52-5a0e-4b8e-9d3a-0c1a1f6f00f0';

void main() {
  late LibraryDatabase db;

  setUp(() => db = LibraryDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  final added = DateTime.utc(2026, 1, 2, 3, 4, 5);

  Future<void> addItem(
    String id, {
    ItemKind kind = ItemKind.book,
    String? parent,
    int order = 0,
    String title = 'T',
  }) => db
      .into(db.items)
      .insert(
        ItemsCompanion.insert(
          id: id,
          kind: kind,
          title: title,
          addedAt: added,
          parentId: Value(parent),
          sortOrder: Value(order),
        ),
      );

  test('schema version is 12', () {
    expect(db.schemaVersion, 12);
    expect(LibraryDatabase.currentSchemaVersion, 12);
  });

  test('foreign keys are enabled on open', () async {
    final row = await db.customSelect('PRAGMA foreign_keys').getSingle();
    expect(row.read<int>('foreign_keys'), 1);
  });

  test('items keep their UUID and fields', () async {
    await addItem(_bookA, title: 'Dune');
    final item = await (db.select(
      db.items,
    )..where((t) => t.id.equals(_bookA))).getSingle();
    expect(item.id, _bookA);
    expect(item.kind, ItemKind.book);
    expect(item.title, 'Dune');
    expect(item.parentId, isNull);
    expect(item.addedAt.toUtc(), added);
  });

  test('parts, chapters and progress round trip', () async {
    await addItem(_bookA);
    await db
        .into(db.bookParts)
        .insert(
          BookPartsCompanion.insert(
            id: 'p1',
            bookId: _bookA,
            partIndex: 0,
            relativePath: 'Books/$_bookA/01.mp3',
            durationMs: const Value(60000),
            sizeBytes: const Value(1234),
          ),
        );
    await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            id: 'c1',
            bookId: _bookA,
            chapterIndex: 0,
            title: 'One',
            startMs: 0,
            endMs: 1000,
          ),
        );
    final pause = DateTime.utc(2026, 2, 3);
    await db
        .into(db.progress)
        .insert(
          ProgressCompanion.insert(
            bookId: _bookA,
            positionMs: const Value(42),
            finished: const Value(true),
            positionBeforeFinishMs: const Value(40),
            lastPauseAt: Value(pause),
            speed: const Value(1.25),
            lastPlayedAt: Value(pause),
          ),
        );

    final part = await db.select(db.bookParts).getSingle();
    expect(part.relativePath, 'Books/$_bookA/01.mp3');
    expect(part.durationMs, 60000);
    final chapter = await db.select(db.chapters).getSingle();
    expect((chapter.title, chapter.startMs, chapter.endMs), ('One', 0, 1000));
    final p = await db.select(db.progress).getSingle();
    expect(p.positionMs, 42);
    expect(p.finished, isTrue);
    expect(p.positionBeforeFinishMs, 40);
    expect(p.lastPauseAt!.toUtc(), pause);
    expect(p.speed, 1.25);
    expect(p.lastPlayedAt!.toUtc(), pause);
  });

  test('progress defaults: position zero, not finished, no speed', () async {
    await addItem(_bookA);
    await db.into(db.progress).insert(ProgressCompanion.insert(bookId: _bookA));
    final p = await db.select(db.progress).getSingle();
    expect(p.positionMs, 0);
    expect(p.finished, isFalse);
    expect(p.speed, isNull);
    expect(p.lastPlayedAt, isNull);
    expect(p.positionBeforeFinishMs, isNull);
  });

  test('deleting a book removes its parts, chapters and progress', () async {
    await addItem(_bookA);
    await addItem(_bookB);
    for (final id in [_bookA, _bookB]) {
      await db
          .into(db.bookParts)
          .insert(
            BookPartsCompanion.insert(
              id: 'p-$id',
              bookId: id,
              partIndex: 0,
              relativePath: 'a.mp3',
            ),
          );
      await db
          .into(db.chapters)
          .insert(
            ChaptersCompanion.insert(
              id: 'c-$id',
              bookId: id,
              chapterIndex: 0,
              title: 'x',
              startMs: 0,
              endMs: 1,
            ),
          );
      await db.into(db.progress).insert(ProgressCompanion.insert(bookId: id));
    }
    await (db.delete(db.items)..where((t) => t.id.equals(_bookA))).go();

    expect((await db.select(db.bookParts).get()).map((e) => e.bookId), [
      _bookB,
    ]);
    expect((await db.select(db.chapters).get()).map((e) => e.bookId), [_bookB]);
    expect((await db.select(db.progress).get()).map((e) => e.bookId), [_bookB]);
  });

  test('deleting a folder removes the books inside', () async {
    await addItem(_folder, kind: ItemKind.folder);
    await addItem(_bookA, parent: _folder);
    await addItem(_bookB);
    await (db.delete(db.items)..where((t) => t.id.equals(_folder))).go();
    expect((await db.select(db.items).get()).map((e) => e.id), [_bookB]);
  });

  test('orphan rows are rejected', () async {
    await expectLater(
      db
          .into(db.bookParts)
          .insert(
            BookPartsCompanion.insert(
              id: 'p',
              bookId: 'missing',
              partIndex: 0,
              relativePath: 'a.mp3',
            ),
          ),
      throwsA(isA<Exception>()),
    );
    await expectLater(
      db.into(db.progress).insert(ProgressCompanion.insert(bookId: 'missing')),
      throwsA(isA<Exception>()),
    );
    await expectLater(
      addItem(_bookA, parent: 'missing'),
      throwsA(isA<Exception>()),
    );
  });

  test('duplicate ids are rejected', () async {
    await addItem(_bookA);
    await expectLater(addItem(_bookA), throwsA(isA<Exception>()));
  });

  test('items order within a folder by sort order', () async {
    await addItem(_folder, kind: ItemKind.folder);
    await addItem(_bookA, parent: _folder, order: 2, title: 'second');
    await addItem(_bookB, parent: _folder, order: 1, title: 'first');
    final rows =
        await (db.select(db.items)
              ..where((t) => t.parentId.equals(_folder))
              ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
            .get();
    expect(rows.map((e) => e.title), ['first', 'second']);
  });

  test('settings round trip and keep unknown keys', () async {
    await db
        .into(db.settings)
        .insert(SettingsCompanion.insert(key: 'theme', value: '"dark"'));
    await db
        .into(db.settings)
        .insert(
          SettingsCompanion.insert(key: 'future.thing', value: '{"a":1}'),
        );
    final all = {
      for (final s in await db.select(db.settings).get()) s.key: s.value,
    };
    expect(all, {'theme': '"dark"', 'future.thing': '{"a":1}'});
  });
}
