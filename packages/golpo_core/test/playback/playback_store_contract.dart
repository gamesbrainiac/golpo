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
    required this.passTime,
    required this.dispose,
  });

  /// The store under test.
  final PlaybackStore store;

  /// An existing book of [durationMs].
  final String bookId;

  /// A second existing book.
  final String otherBookId;

  /// Duration of [bookId] (at least one hour).
  final int durationMs;

  /// Moves the store's clock forward so that later writes get later times.
  final void Function(Duration) passTime;

  /// Releases resources.
  final Future<void> Function() dispose;
}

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

    test(
      'an unplayed book reads as defaults; an unknown book as null',
      () async {
        expect(await store.load(f.bookId), SavedPlayback(bookId: f.bookId));
        expect(await store.load('nope'), isNull);
        expect(await store.lastPlayedBookId(), isNull);
      },
    );

    test('a saved position is visible at once and after flush', () async {
      await store.savePosition(f.bookId, 90000);
      expect((await store.load(f.bookId))!.positionMs, 90000);
      await store.flush();
      expect((await store.load(f.bookId))!.positionMs, 90000);
    });

    test('positions are clamped into the book', () async {
      await store.savePosition(f.bookId, -5);
      expect((await store.load(f.bookId))!.positionMs, 0);
      await store.savePosition(f.bookId, f.durationMs * 2);
      expect((await store.load(f.bookId))!.positionMs, f.durationMs);
    });

    test(
      'finish moves to the end and unfinish restores the position',
      () async {
        await store.savePosition(f.bookId, 60000);
        await store.markFinished(f.bookId);
        var s = (await store.load(f.bookId))!;
        expect(s.finished, isTrue);
        expect(s.positionMs, f.durationMs);
        await store.markFinished(f.bookId);
        expect((await store.load(f.bookId))!.positionMs, f.durationMs);
        await store.markUnfinished(f.bookId);
        s = (await store.load(f.bookId))!;
        expect(s.finished, isFalse);
        expect(s.positionMs, 60000);
      },
    );

    test('recordPause and recordPlayed set their times', () async {
      await store.recordPause(f.bookId);
      await store.recordPlayed(f.bookId);
      final s = (await store.load(f.bookId))!;
      expect(s.lastPauseAt, isNotNull);
      expect(s.lastPlayedAt, isNotNull);
    });

    test('speed round-trips, clears with null and is range checked', () async {
      await store.setSpeed(f.bookId, 1.35);
      expect((await store.load(f.bookId))!.speed, 1.35);
      await store.setSpeed(f.bookId, null);
      expect((await store.load(f.bookId))!.speed, isNull);
      await expectLater(store.setSpeed(f.bookId, 4.5), throwsArgumentError);
      await expectLater(store.setSpeed(f.bookId, 0.4), throwsArgumentError);
    });

    test('lastPlayedBookId follows the latest unfinished play', () async {
      await store.recordPlayed(f.bookId);
      f.passTime(const Duration(minutes: 1));
      await store.recordPlayed(f.otherBookId);
      expect(await store.lastPlayedBookId(), f.otherBookId);
      await store.markFinished(f.otherBookId);
      expect(await store.lastPlayedBookId(), f.bookId);
    });

    test('writes for an unknown book throw PlaybackStoreException', () async {
      await expectLater(
        store.savePosition('nope', 1),
        throwsA(isA<PlaybackStoreException>()),
      );
      await expectLater(
        store.recordPause('nope'),
        throwsA(isA<PlaybackStoreException>()),
      );
      await expectLater(
        store.markFinished('nope'),
        throwsA(isA<PlaybackStoreException>()),
      );
      await expectLater(
        store.setSpeed('nope', 1.0),
        throwsA(isA<PlaybackStoreException>()),
      );
    });
  });
}
