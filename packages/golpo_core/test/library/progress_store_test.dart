import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../steps/fake_timers.dart';

const _hour = 3600 * 1000;

void main() {
  late LibraryDatabase db;
  late DriftLibraryRepository repo;
  late FakeTimers timers;
  late DriftProgressStore store;
  var now = DateTime(2026, 12, 9, 12);

  Future<String> book(String title, {int hours = 2}) async =>
      (await repo.createBook(
        NewBook(
          title: title,
          files: [
            NewBookFile(
              relativePath: '$title-1.mp3',
              durationMs: hours * _hour,
            ),
            NewBookFile(relativePath: '$title-2.mp3', durationMs: _hour),
          ],
        ),
      )).id;

  // A book of two files: hours + 1 hour in total.
  int total(int hours) => (hours + 1) * _hour;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    now = DateTime(2026, 12, 9, 12);
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    timers = FakeTimers();
    store = DriftProgressStore(db, clock: () => now, timers: timers.create);
  });
  tearDown(() => db.close());

  Future<int?> stored(String id) async => (await (db.select(
    db.progress,
  )..where((t) => t.bookId.equals(id))).getSingleOrNull())?.positionMs;

  group('position', () {
    test(
      'a never played book reads as a default, a missing one as null',
      () async {
        final id = await book('A');
        expect(await store.getProgress(id), BookProgress(bookId: id));
        expect(await store.getProgress('nope'), isNull);
      },
    );

    test('clamps below zero', () async {
      final id = await book('A');
      await store.setPosition(id, -500);
      await store.flush();
      expect(await stored(id), 0);
    });

    test('clamps beyond the duration of all files', () async {
      final id = await book('A');
      await store.setPosition(id, 10 * _hour);
      await store.flush();
      expect(await stored(id), total(2));
    });

    test('a stored position past a shortened book reads clamped', () async {
      final id = await book('A');
      await store.setPosition(id, total(2) - 1);
      await store.flush();
      await (db.update(db.bookParts)..where((t) => t.bookId.equals(id))).write(
        const BookPartsCompanion(durationMs: Value(1000)),
      );
      final progress = await store.getProgress(id);
      expect(progress!.positionMs, 2000);
    });

    test('unknown duration only clamps below zero', () async {
      final id = (await repo.createBook(const NewBook(title: 'U'))).id;
      await store.setPosition(id, 99 * _hour);
      await store.flush();
      expect(await stored(id), 99 * _hour);
    });

    test('fraction is position over duration', () {
      const p = BookProgress(bookId: 'x', positionMs: 250);
      expect(p.fraction(1000), 0.25);
      expect(p.fraction(0), 0);
    });
  });

  group('debounce', () {
    test('coalesces updates and writes the latest once per interval', () async {
      final id = await book('A');
      for (var i = 1; i <= 10; i++) {
        await store.setPosition(id, i * 1000);
      }
      expect(await stored(id), isNull);
      expect(timers.active, 1);
      timers.elapse(store.interval);
      await store.flush(); // waits for the write the timer started
      expect(await stored(id), 10000);
    });

    test('a steady stream still writes every interval', () async {
      final id = await book('A');
      await store.setPosition(id, 1000);
      timers.elapse(store.interval);
      await store.flush();
      expect(await stored(id), 1000);
      await store.setPosition(id, 2000);
      timers.elapse(store.interval);
      await store.flush();
      expect(await stored(id), 2000);
    });

    test('reads see the pending position before it is written', () async {
      final id = await book('A');
      await store.setPosition(id, 7000);
      expect((await store.getProgress(id))!.positionMs, 7000);
      expect(await stored(id), isNull);
    });

    test('flush writes immediately and cancels the timer', () async {
      final id = await book('A');
      await store.setPosition(id, 4000);
      await store.flush();
      expect(await stored(id), 4000);
      expect(timers.active, 0);
    });

    test('an unchanged value causes no write', () async {
      final id = await book('A');
      await store.setPosition(id, 4000);
      await store.flush();
      var writes = 0;
      final sub = db
          .tableUpdates(TableUpdateQuery.onTable(db.progress))
          .listen((_) => writes++);
      await store.setPosition(id, 4000);
      await store.flush();
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(writes, 0);
    });

    test('several books are each written with their latest value', () async {
      final a = await book('A');
      final b = await book('B');
      await store.setPosition(a, 1000);
      await store.setPosition(b, 2000);
      await store.setPosition(a, 3000);
      await store.flush();
      expect(await stored(a), 3000);
      expect(await stored(b), 2000);
    });

    test('a position for a deleted book is dropped', () async {
      final id = await book('A');
      await store.setPosition(id, 1000);
      await repo.delete(id);
      await store.flush();
      expect(await db.select(db.progress).get(), isEmpty);
    });
  });

  group('restart and crash', () {
    late Directory dir;
    late File file;

    setUp(() => dir = Directory.systemTemp.createTempSync('golpo_progress_'));
    tearDown(() => dir.deleteSync(recursive: true));

    LibraryDatabase open() => LibraryDatabase(NativeDatabase(file));

    test('flushed position survives a restart', () async {
      file = File('${dir.path}/lib.sqlite');
      final first = open();
      final id = await (DriftLibraryRepository(first).createBook(
        const NewBook(
          title: 'A',
          files: [NewBookFile(relativePath: 'a.mp3', durationMs: _hour)],
        ),
      )).then((b) => b.id);
      final s = DriftProgressStore(first, timers: FakeTimers().create);
      await s.setPosition(id, 1234000);
      await s.setSpeed(id, 1.5);
      await s.flush();
      await first.close();

      final second = open();
      final progress = await DriftProgressStore(second).getProgress(id);
      expect(progress!.positionMs, 1234000);
      expect(progress.speed, 1.5);
      await second.close();
    });

    test(
      'a crash before the flush loses at most the debounce window',
      () async {
        file = File('${dir.path}/crash.sqlite');
        final first = open();
        final id = await (DriftLibraryRepository(first).createBook(
          const NewBook(
            title: 'A',
            files: [NewBookFile(relativePath: 'a.mp3', durationMs: _hour)],
          ),
        )).then((b) => b.id);
        final fake = FakeTimers();
        final s = DriftProgressStore(first, timers: fake.create);
        // Position advances 1 s per update; the timer fires after 2 s.
        await s.setPosition(id, 1000);
        await s.setPosition(id, 2000);
        fake.elapse(s.interval);
        await s.flush();
        await s.setPosition(id, 3000); // never written: the process dies here
        await first.close();

        final second = open();
        final progress = await DriftProgressStore(second).getProgress(id);
        expect(progress!.positionMs, 2000);
        expect(3000 - progress.positionMs, lessThanOrEqualTo(1000));
        await second.close();
      },
    );
  });

  group('resetProgress', () {
    test(
      'clears position, finished flag and play times, keeps speed',
      () async {
        final id = await book('A');
        await store.setPosition(id, 600000);
        await store.setSpeed(id, 1.5);
        await store.recordPlayed(id);
        await store.recordPause(id);
        await store.markFinished(id);

        await store.resetProgress(id);

        final p = (await store.getProgress(id))!;
        expect(p.positionMs, 0);
        expect(p.finished, isFalse);
        expect(p.positionBeforeFinishMs, isNull);
        expect(p.lastPlayedAt, isNull);
        expect(p.lastPauseAt, isNull);
        expect(p.speed, 1.5);
        expect(await store.lastPlayedBook(), isNull);
      },
    );

    test('discards a pending position write', () async {
      final id = await book('A');
      await store.setPosition(id, 5000);
      await store.resetProgress(id);
      await store.flush();
      expect((await store.getProgress(id))!.positionMs, 0);
    });

    test('an unknown book is not found', () async {
      await expectLater(
        store.resetProgress('nope'),
        throwsA(isA<LibraryException>()),
      );
    });
  });

  group('finished', () {
    test('finish remembers the position and unfinish restores it', () async {
      final id = await book('A');
      await store.setPosition(id, 600000);
      await store.markFinished(id);
      var p = (await store.getProgress(id))!;
      expect(p.finished, isTrue);
      expect(p.positionBeforeFinishMs, 600000);
      expect(p.positionMs, total(2));

      await store.markUnfinished(id);
      p = (await store.getProgress(id))!;
      expect(p.finished, isFalse);
      expect(p.positionMs, 600000);
      expect(p.positionBeforeFinishMs, isNull);
    });

    test('finishing twice keeps the first remembered position', () async {
      final id = await book('A');
      await store.setPosition(id, 5000);
      await store.markFinished(id);
      await store.markFinished(id);
      expect((await store.getProgress(id))!.positionBeforeFinishMs, 5000);
    });

    test('unfinish on an unfinished book changes nothing', () async {
      final id = await book('A');
      await store.setPosition(id, 5000);
      await store.markUnfinished(id);
      expect((await store.getProgress(id))!.positionMs, 5000);
    });

    test('an unknown book is refused', () async {
      await expectLater(
        store.markFinished('nope'),
        throwsA(
          isA<LibraryException>().having(
            (e) => e.kind,
            'kind',
            LibraryErrorKind.notFound,
          ),
        ),
      );
    });
  });

  group('speed, pause and played', () {
    test('set, read and clear a per-book speed', () async {
      final id = await book('A');
      await store.setSpeed(id, 1.25);
      expect((await store.getProgress(id))!.speed, 1.25);
      await store.setSpeed(id, null);
      expect((await store.getProgress(id))!.speed, isNull);
    });

    test('rejects speeds outside 0.5 to 4.0', () async {
      final id = await book('A');
      for (final bad in [0.49, 4.01, 0.0, -1.0, double.nan]) {
        await expectLater(
          store.setSpeed(id, bad),
          throwsA(
            isA<LibraryException>().having(
              (e) => e.kind,
              'kind',
              LibraryErrorKind.invalidSpeed,
            ),
          ),
        );
      }
      await store.setSpeed(id, 0.5);
      await store.setSpeed(id, 4.0);
      expect((await store.getProgress(id))!.speed, 4.0);
    });

    test('pause time is recorded and flushes the position', () async {
      final id = await book('A');
      await store.setPosition(id, 9000);
      await store.recordPause(id);
      final p = (await store.getProgress(id))!;
      expect(p.lastPauseAt, now);
      expect(await stored(id), 9000);
    });

    test('played time is recorded', () async {
      final id = await book('A');
      await store.recordPlayed(id);
      expect((await store.getProgress(id))!.lastPlayedAt, now);
    });

    test('watchProgress emits changes', () async {
      final id = await book('A');
      final seen = <int?>[];
      final sub = store
          .watchProgress(id)
          .listen((p) => seen.add(p?.positionMs));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await store.setPosition(id, 500);
      await store.flush();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await sub.cancel();
      expect(seen.first, 0);
      expect(seen.last, 500);
    });
  });

  group('lastPlayedBook', () {
    Future<void> playedAt(String id, DateTime at) async {
      now = at;
      await store.recordPlayed(id);
    }

    test('is null with no books or nothing played', () async {
      expect(await store.lastPlayedBook(), isNull);
      await book('A');
      expect(await store.lastPlayedBook(), isNull);
    });

    test('returns the most recently played book', () async {
      final a = await book('A');
      final b = await book('B');
      await playedAt(a, DateTime(2026, 12, 9, 10));
      await playedAt(b, DateTime(2026, 12, 9, 9));
      expect((await store.lastPlayedBook())!.id, a);
    });

    test('skips finished books and falls back to the next one', () async {
      final a = await book('A');
      final b = await book('B');
      await playedAt(b, DateTime(2026, 12, 9, 9));
      await playedAt(a, DateTime(2026, 12, 9, 10));
      await store.markFinished(a);
      expect((await store.lastPlayedBook())!.id, b);
      await store.markFinished(b);
      expect(await store.lastPlayedBook(), isNull);
      await store.markUnfinished(a);
      expect((await store.lastPlayedBook())!.id, a);
    });

    test('deleting the last played book falls back', () async {
      final a = await book('A');
      final b = await book('B');
      await playedAt(b, DateTime(2026, 12, 9, 9));
      await playedAt(a, DateTime(2026, 12, 9, 10));
      await repo.delete(a);
      expect((await store.lastPlayedBook())!.id, b);
    });
  });

  group('watchLastPlayedBook', () {
    test('follows plays, finishing and deletion', () async {
      final a = await book('A');
      final b = await book('B');
      final seen = <String?>[];
      final sub = store.watchLastPlayedBook().distinct().listen(
        (book) => seen.add(book?.id),
      );
      Future<void> settle() => Future<void>.delayed(Duration.zero);
      await settle();
      expect(seen, [null]);

      now = DateTime(2026, 12, 9, 9);
      await store.recordPlayed(b);
      await settle();
      now = DateTime(2026, 12, 9, 10);
      await store.recordPlayed(a);
      await settle();
      expect(seen, [null, b, a]);

      await store.setPosition(a, 1000);
      await store.flush();
      await settle();
      expect(seen, [null, b, a], reason: 'progress alone changes nothing');

      await store.markFinished(a);
      await settle();
      expect(seen.last, b);

      await repo.delete(b);
      await settle();
      expect(seen.last, isNull);
      await sub.cancel();
    });
  });

  group('delete', () {
    test('deleting a book removes its progress', () async {
      final id = await book('A');
      await store.setPosition(id, 1000);
      await store.setSpeed(id, 2);
      await store.flush();
      expect(await db.select(db.progress).get(), hasLength(1));
      await repo.delete(id);
      expect(await db.select(db.progress).get(), isEmpty);
      expect(await store.getProgress(id), isNull);
    });
  });
}
