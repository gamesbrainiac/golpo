/// Behaviour every [PlaybackStore] must show.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

/// What a contract run needs from an implementation.
final class PlaybackStoreFixture {
  /// Creates a fixture.
  const PlaybackStoreFixture({
    required this.store,
    required this.bookId,
    required this.otherBookId,
    required this.durationMs,
    required this.otherDurationMs,
    required this.now,
    required this.passTime,
    required this.reopen,
    required this.dispose,
  });

  /// The store under test.
  final PlaybackStore store;

  /// An existing book of [durationMs].
  final String bookId;

  /// A second existing book of [otherDurationMs].
  final String otherBookId;

  /// Duration of [bookId] (at least one hour).
  final int durationMs;

  /// Duration of [otherBookId] (at least one minute).
  final int otherDurationMs;

  /// The store's clock reading. It starts on a whole second, and [passTime]
  /// is only called with whole seconds, because the library stores times to
  /// the second.
  final DateTime Function() now;

  /// Moves the store's clock forward so that later writes get later times.
  final void Function(Duration) passTime;

  /// A new store over what [store] has made durable so far, as a restarted
  /// process reads it; [store] is not flushed first.
  final Future<PlaybackStore> Function() reopen;

  /// Releases resources.
  final Future<void> Function() dispose;
}

/// Same instant, whatever the time zone of the two values.
Matcher _at(DateTime t) => isA<DateTime>().having(
  (d) => d.millisecondsSinceEpoch,
  'millisecondsSinceEpoch',
  t.millisecondsSinceEpoch,
);

/// Registers the contract tests; [create] makes a fresh fixture per test.
void playbackStoreContract(
  String name,
  Future<PlaybackStoreFixture> Function() create,
) {
  group('PlaybackStore contract: $name', () {
    late PlaybackStoreFixture f;
    late PlaybackStore store;
    setUp(() async {
      f = await create();
      store = f.store;
    });
    tearDown(() => f.dispose());

    Future<SavedPlayback> load([String? id]) async =>
        (await store.load(id ?? f.bookId))!;

    group('unknown and unplayed books', () {
      test(
        'an unplayed book reads as defaults; an unknown book as null',
        () async {
          expect(await store.load(f.bookId), SavedPlayback(bookId: f.bookId));
          expect(await store.load('nope'), isNull);
          expect(await store.lastPlayedBookId(), isNull);
        },
      );

      test('a write to one book leaves the other at defaults', () async {
        await store.savePosition(f.bookId, 1000);
        await store.setSpeed(f.bookId, 2);
        await store.recordPlayed(f.bookId);
        await store.markFinished(f.bookId);
        expect(
          await store.load(f.otherBookId),
          SavedPlayback(bookId: f.otherBookId),
        );
      });

      test('writes for an unknown book throw PlaybackStoreException', () async {
        final writes = <String, Future<void> Function()>{
          'savePosition': () => store.savePosition('nope', 1),
          'recordPause': () => store.recordPause('nope'),
          'recordPlayed': () => store.recordPlayed('nope'),
          'markFinished': () => store.markFinished('nope'),
          'markUnfinished': () => store.markUnfinished('nope'),
          'setSpeed': () => store.setSpeed('nope', 1.0),
        };
        for (final MapEntry(key: name, value: write) in writes.entries) {
          await expectLater(
            write(),
            throwsA(
              isA<PlaybackStoreException>().having(
                (e) => e.bookId,
                'bookId',
                'nope',
              ),
            ),
            reason: name,
          );
        }
        expect(await store.load('nope'), isNull);
        expect(await store.lastPlayedBookId(), isNull);
      });
    });

    group('position', () {
      test('a saved position is visible at once and after flush', () async {
        await store.savePosition(f.bookId, 90000);
        expect((await load()).positionMs, 90000);
        await store.flush();
        expect((await load()).positionMs, 90000);
      });

      test('the last saved position wins', () async {
        await store.savePosition(f.bookId, 1000);
        await store.savePosition(f.bookId, 5000);
        await store.savePosition(f.bookId, 3000);
        expect((await load()).positionMs, 3000);
        await store.flush();
        expect((await load()).positionMs, 3000);
      });

      test('positions are clamped into the book', () async {
        await store.savePosition(f.bookId, -5);
        expect((await load()).positionMs, 0);
        await store.savePosition(f.bookId, f.durationMs * 2);
        expect((await load()).positionMs, f.durationMs);
        await store.flush();
        expect((await load()).positionMs, f.durationMs);
      });

      test('positions of two books are kept apart', () async {
        await store.savePosition(f.bookId, 7000);
        await store.savePosition(f.otherBookId, 8000);
        await store.flush();
        expect((await load()).positionMs, 7000);
        expect((await load(f.otherBookId)).positionMs, 8000);
      });

      test('a flushed position survives a reopen', () async {
        await store.savePosition(f.bookId, 42000);
        await store.flush();
        final reopened = await f.reopen();
        expect((await reopened.load(f.bookId))!.positionMs, 42000);
      });
    });

    group('pause time', () {
      test(
        'recordPause stores the clock time and a later one replaces it',
        () async {
          final first = f.now();
          await store.recordPause(f.bookId);
          expect((await load()).lastPauseAt, _at(first));
          f.passTime(const Duration(minutes: 5));
          final second = f.now();
          await store.recordPause(f.bookId);
          expect((await load()).lastPauseAt, _at(second));
          expect((await load(f.otherBookId)).lastPauseAt, isNull);
        },
      );

      test('recordPause makes the pending position durable', () async {
        await store.savePosition(f.bookId, 61000);
        await store.recordPause(f.bookId);
        final s = (await (await f.reopen()).load(f.bookId))!;
        expect(s.positionMs, 61000);
        expect(s.lastPauseAt, _at(f.now()));
      });
    });

    group('speed', () {
      test('speed round-trips and clears with null', () async {
        await store.setSpeed(f.bookId, 1.35);
        expect((await load()).speed, 1.35);
        expect((await load(f.otherBookId)).speed, isNull);
        await store.setSpeed(f.bookId, null);
        expect((await load()).speed, isNull);
      });

      test('the bounds 0.5 and 4.0 are allowed', () async {
        await store.setSpeed(f.bookId, 0.5);
        expect((await load()).speed, 0.5);
        await store.setSpeed(f.bookId, 4.0);
        expect((await load()).speed, 4.0);
      });

      test('an out-of-range speed throws and changes nothing', () async {
        await store.setSpeed(f.bookId, 1.5);
        for (final bad in [4.5, 0.4, 0.0, -1.0, double.nan]) {
          await expectLater(
            store.setSpeed(f.bookId, bad),
            throwsArgumentError,
            reason: '$bad',
          );
        }
        expect((await load()).speed, 1.5);
      });

      test('a speed is durable and keeps the pending position', () async {
        await store.savePosition(f.bookId, 12000);
        await store.setSpeed(f.bookId, 2.25);
        final s = (await (await f.reopen()).load(f.bookId))!;
        expect(s.speed, 2.25);
        expect(s.positionMs, 12000);
      });
    });

    group('finished flag', () {
      test(
        'finish moves to the end and unfinish restores the position',
        () async {
          await store.savePosition(f.bookId, 60000);
          await store.markFinished(f.bookId);
          var s = await load();
          expect(s.finished, isTrue);
          expect(s.positionMs, f.durationMs);
          await store.markFinished(f.bookId);
          expect((await load()).positionMs, f.durationMs);
          await store.markUnfinished(f.bookId);
          s = await load();
          expect(s.finished, isFalse);
          expect(s.positionMs, 60000);
        },
      );

      test('unfinish of a book that is not finished changes nothing', () async {
        await store.savePosition(f.bookId, 30000);
        await store.markUnfinished(f.bookId);
        final s = await load();
        expect(s.finished, isFalse);
        expect(s.positionMs, 30000);
      });

      test(
        'finishing an unplayed book and unfinishing it returns to 0',
        () async {
          await store.markFinished(f.bookId);
          expect((await load()).positionMs, f.durationMs);
          await store.markUnfinished(f.bookId);
          expect((await load()).positionMs, 0);
        },
      );

      test('finish and the position before it survive a reopen', () async {
        await store.savePosition(f.bookId, 45000);
        await store.markFinished(f.bookId);
        final reopened = await f.reopen();
        final s = (await reopened.load(f.bookId))!;
        expect(s.finished, isTrue);
        expect(s.positionMs, f.durationMs);
        await reopened.markUnfinished(f.bookId);
        expect((await reopened.load(f.bookId))!.positionMs, 45000);
      });

      test('finish keeps the speed and the times', () async {
        await store.setSpeed(f.bookId, 1.25);
        await store.recordPlayed(f.bookId);
        await store.recordPause(f.bookId);
        await store.markFinished(f.bookId);
        final s = await load();
        expect(s.speed, 1.25);
        expect(s.lastPlayedAt, _at(f.now()));
        expect(s.lastPauseAt, _at(f.now()));
      });
    });

    group('last played book', () {
      test('recordPlayed stores the clock time', () async {
        final at = f.now();
        await store.recordPlayed(f.bookId);
        expect((await load()).lastPlayedAt, _at(at));
        expect(await store.lastPlayedBookId(), f.bookId);
      });

      test('lastPlayedBookId follows the latest unfinished play', () async {
        await store.recordPlayed(f.bookId);
        f.passTime(const Duration(minutes: 1));
        await store.recordPlayed(f.otherBookId);
        expect(await store.lastPlayedBookId(), f.otherBookId);
        f.passTime(const Duration(minutes: 1));
        await store.recordPlayed(f.bookId);
        expect(await store.lastPlayedBookId(), f.bookId);
        await store.markFinished(f.bookId);
        expect(await store.lastPlayedBookId(), f.otherBookId);
        await store.markUnfinished(f.bookId);
        expect(await store.lastPlayedBookId(), f.bookId);
      });

      test(
        'no book is last played when every played book is finished',
        () async {
          await store.recordPlayed(f.bookId);
          await store.markFinished(f.bookId);
          expect(await store.lastPlayedBookId(), isNull);
        },
      );

      test(
        'a position, pause or speed alone does not count as played',
        () async {
          await store.savePosition(f.bookId, 1000);
          await store.recordPause(f.bookId);
          await store.setSpeed(f.bookId, 2);
          await store.flush();
          expect(await store.lastPlayedBookId(), isNull);
        },
      );

      test('the last played book survives a reopen', () async {
        await store.recordPlayed(f.otherBookId);
        f.passTime(const Duration(seconds: 3));
        await store.recordPlayed(f.bookId);
        final reopened = await f.reopen();
        expect(await reopened.lastPlayedBookId(), f.bookId);
        expect((await reopened.load(f.bookId))!.lastPlayedAt, _at(f.now()));
      });
    });

    test('everything written survives a reopen after flush', () async {
      await store.savePosition(f.bookId, 2000);
      await store.setSpeed(f.bookId, 0.75);
      await store.recordPlayed(f.bookId);
      f.passTime(const Duration(seconds: 10));
      await store.recordPause(f.bookId);
      await store.savePosition(f.bookId, 9000);
      await store.savePosition(f.otherBookId, 4000);
      await store.flush();
      final reopened = await f.reopen();
      final s = (await reopened.load(f.bookId))!;
      expect(s.positionMs, 9000);
      expect(s.speed, 0.75);
      expect(s.finished, isFalse);
      expect(s.lastPauseAt, _at(f.now()));
      expect(
        s.lastPlayedAt,
        _at(f.now().subtract(const Duration(seconds: 10))),
      );
      expect((await reopened.load(f.otherBookId))!.positionMs, 4000);
      expect(await reopened.lastPlayedBookId(), f.bookId);
    });
  });
}
