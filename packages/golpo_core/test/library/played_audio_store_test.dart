// Played audio and the answer about earlier listening in the library
// (add-book-summaries task 3.2, design D15 and D16).
@Timeout(Duration(seconds: 30))
library;

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../steps/fake_timers.dart';

const _hour = 3600000;

void main() {
  late LibraryDatabase db;
  late DriftLibraryRepository repo;
  late DriftProgressStore store;
  late String book;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    store = DriftProgressStore(db, timers: FakeTimers().create);
    book = (await repo.createBook(
      const NewBook(
        title: 'A',
        files: [NewBookFile(relativePath: 'a.mp3', durationMs: 10 * _hour)],
      ),
    )).id;
  });
  tearDown(() => db.close());

  Future<void> play(int from, int to) async {
    await store.setPosition(book, to, played: [PlayedSpan(from, to)]);
    await store.flush();
  }

  Future<List<PlayedSpan>> rows() async => [
    for (final r in await db.select(db.playedStretches).get())
      PlayedSpan(r.startMs, r.endMs),
  ];

  test('500 sittings are one row', () async {
    for (var i = 0; i < 500; i++) {
      // Each resumes a little before the end of the last one.
      await play(i * 60000 - (i.isEven ? 0 : 3000), (i + 1) * 60000);
    }
    expect(await rows(), const [PlayedSpan(0, 500 * 60000)]);
  });

  test('stretches apart stay apart until one touches both', () async {
    await play(100000, 200000);
    await play(0, 50000);
    await play(300000, 400000);
    expect(await store.playedSpans(book), const [
      PlayedSpan(0, 50000),
      PlayedSpan(100000, 200000),
      PlayedSpan(300000, 400000),
    ]);
    await play(150000, 350000);
    expect(await store.playedSpans(book), const [
      PlayedSpan(0, 50000),
      PlayedSpan(100000, 400000),
    ]);
  });

  test('a stretch that is stored already writes nothing', () async {
    await play(0, 50000);
    var writes = 0;
    final sub = db
        .tableUpdates(TableUpdateQuery.onTable(db.playedStretches))
        .listen((_) => writes++);
    await play(10000, 40000);
    await pumpEventQueue();
    await sub.cancel();
    expect(writes, 0);
  });

  test('waiting stretches are seen, and written with the position', () async {
    await store.setPosition(book, 5000, played: const [PlayedSpan(0, 5000)]);
    await store.setPosition(book, 9000, played: const [PlayedSpan(0, 9000)]);
    expect(await store.playedSpans(book), const [PlayedSpan(0, 9000)]);
    expect(await rows(), isEmpty);
    await store.flush();
    expect(await rows(), const [PlayedSpan(0, 9000)]);
  });

  test('the player\'s store passes them on', () async {
    await ProgressPlaybackStore(store)
        .savePosition(book, 9000, played: const [PlayedSpan(0, 9000)]);
    expect(await store.playedSpans(book), const [PlayedSpan(0, 9000)]);
  });

  test('a write that failed is tried again', () async {
    await db.customStatement(
      'CREATE TRIGGER no BEFORE INSERT ON played_stretches '
      "BEGIN SELECT RAISE(ABORT, 'no'); END",
    );
    await store.setPosition(book, 5000, played: const [PlayedSpan(0, 5000)]);
    await expectLater(store.flush(), throwsA(anything));
    await db.customStatement('DROP TRIGGER no');
    await store.flush();
    expect(await rows(), const [PlayedSpan(0, 5000)]);
    expect((await store.getProgress(book))!.positionMs, 5000);
  });

  test('a position and "finished" add nothing', () async {
    await store.setPosition(book, 5 * _hour);
    await store.markFinished(book);
    await store.markUnfinished(book);
    expect(await store.playedSpans(book), isEmpty);
  });

  test('a book deleted while playing is no error', () async {
    await store.setPosition(book, 5000, played: const [PlayedSpan(0, 5000)]);
    await repo.delete(book);
    await store.flush();
    expect(await rows(), isEmpty);
  });

  test('the first answer stays; a yes counts as played', () async {
    expect(await store.heardBefore(book), isNull);
    await store.answerHeardBefore(book, heard: true, upToMs: 90000);
    await store.answerHeardBefore(book, heard: false, upToMs: 1);
    expect(await store.heardBefore(book), isTrue);
    expect(await store.playedSpans(book), const [PlayedSpan(0, 90000)]);

    await store.answerHeardBefore('gone', heard: true, upToMs: 90000);
    expect(await store.heardBefore('gone'), isNull);
  });

  test('"Reset progress" clears what was played and the answer', () async {
    final other = (await repo.createBook(
      const NewBook(
        title: 'B',
        files: [NewBookFile(relativePath: 'b.mp3', durationMs: _hour)],
      ),
    )).id;
    for (final id in [book, other]) {
      await store.answerHeardBefore(id, heard: false, upToMs: 90000);
      await store.setPosition(id, 5000, played: const [PlayedSpan(0, 5000)]);
    }
    await store.resetProgress(book);
    await store.flush();
    expect(await store.playedSpans(book), isEmpty);
    expect(await store.heardBefore(book), isNull);
    expect(await store.playedSpans(other), const [PlayedSpan(0, 5000)]);
    expect(await store.heardBefore(other), isFalse);
  });
}
