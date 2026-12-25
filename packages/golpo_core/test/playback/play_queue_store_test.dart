@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

NewBook _book(String id) => NewBook(
  id: id,
  title: id,
  contentHash: 'hash-$id',
  files: [NewBookFile(relativePath: '$id.mp3', sizeBytes: 1, durationMs: 1000)],
);

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('golpo_play_queue_');
    path = '${dir.path}/library.sqlite';
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<LibraryDatabase> open() async {
    final db = LibraryDatabase(NativeDatabase(File(path)));
    await db.customSelect('SELECT 1').get();
    return db;
  }

  test('the queue set before a restart is back, in order, after it', () async {
    var db = await open();
    var repo = DriftLibraryRepository(db);
    for (final id in ['a', 'b', 'c', 'd']) {
      await repo.createBook(_book(id));
    }
    var queue = PlayQueue(store: DriftPlayQueueStore(db));
    await queue.restore();
    expect(queue.ids, isEmpty);
    queue
      ..add('a')
      ..add('b')
      ..add('c')
      ..add('d')
      ..add('b') // duplicate: no change
      ..move(3, 0) // d a b c
      ..remove('b'); // d a c
    await queue.saved;
    await queue.dispose();
    await db.close();

    db = await open();
    repo = DriftLibraryRepository(db);
    queue = PlayQueue(store: DriftPlayQueueStore(db));
    final seen = <List<String>>[];
    queue.changes.listen(seen.add);
    await queue.restore();
    expect(queue.ids, ['d', 'a', 'c']);
    expect(seen.last, ['d', 'a', 'c']);

    expect(queue.takeNext(), 'd');
    await queue.saved;
    expect(await DriftPlayQueueStore(db).load(), ['a', 'c']);
    queue.clear();
    await queue.saved;
    expect(await DriftPlayQueueStore(db).load(), isEmpty);
    await queue.dispose();
    await db.close();
  });

  test('a deleted book leaves the stored queue and is not restored', () async {
    final db = await open();
    final repo = DriftLibraryRepository(db);
    for (final id in ['a', 'b', 'c']) {
      await repo.createBook(_book(id));
    }
    final store = DriftPlayQueueStore(db);
    await store.save(['a', 'b', 'c']);
    await db.customStatement("DELETE FROM items WHERE id = 'b'");
    expect(await store.load(), ['a', 'c']);

    // A row that escaped the foreign key (foreign keys off) is dropped on load.
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await db.customStatement(
      "INSERT INTO play_queue (book_id, position) VALUES ('ghost', 9)",
    );
    await db.customStatement('PRAGMA foreign_keys = ON');
    expect(await store.load(), ['a', 'c']);
    expect(
      await db.customSelect('SELECT 1 FROM play_queue').get(),
      hasLength(2),
    );
    await db.close();
  });

  test('saving leaves out missing books and repeats, order kept', () async {
    final db = await open();
    final repo = DriftLibraryRepository(db);
    for (final id in ['a', 'b']) {
      await repo.createBook(_book(id));
    }
    final store = DriftPlayQueueStore(db);
    await store.save(['b', 'gone', 'a', 'b']);
    expect(await store.load(), ['b', 'a']);
    await db.close();
  });

  test('positions are unique and the queue is never half written', () async {
    final db = await open();
    final repo = DriftLibraryRepository(db);
    for (final id in ['a', 'b']) {
      await repo.createBook(_book(id));
    }
    await DriftPlayQueueStore(db).save(['a', 'b']);
    await expectLater(
      db.customStatement(
        "INSERT INTO play_queue (book_id, position) VALUES ('a2', 0)",
      ),
      throwsA(anything),
    );
    await db.close();
  });

  test('entries added before the restore finished stay after stored ones', () {
    final queue = PlayQueue(store: InMemoryPlayQueueStore(['x', 'y']))
      ..add('z')
      ..add('x');
    return queue.restore().then((_) async {
      expect(queue.ids, ['x', 'y', 'z']);
      await queue.saved;
    });
  });

  test(
    'every change is saved, in order, and a failing save is survived',
    () async {
      final store = InMemoryPlayQueueStore();
      final queue = PlayQueue(store: store);
      await queue.restore();
      queue
        ..add('a')
        ..add('b')
        ..move(1, 0)
        ..remove('a')
        ..clear();
      await queue.saved;
      expect(store.saves, 5);
      expect(await store.load(), isEmpty);

      final broken = PlayQueue(store: _FailingStore());
      await broken.restore();
      broken.add('a');
      await broken.saved; // does not throw
      expect(broken.ids, ['a']);
    },
  );

  test('without a store the queue is memory only', () async {
    final queue = PlayQueue()..add('a');
    await queue.restore();
    await queue.saved;
    expect(queue.ids, ['a']);
  });

  test('raw table: ids stored head first with positions from 0', () async {
    final db = await open();
    await DriftLibraryRepository(db).createBook(_book('a'));
    await DriftPlayQueueStore(db).save(['a']);
    await db.close();
    final raw = sqlite3.open(path);
    addTearDown(raw.close);
    expect(
      raw.select('SELECT book_id, position FROM play_queue').single.values,
      ['a', 0],
    );
  });
}

final class _FailingStore implements PlayQueueStore {
  @override
  Future<List<String>> load() async => const [];

  @override
  Future<void> save(List<String> ids) async => throw StateError('disk full');
}
