@Tags(['playback-background'])
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

const _book = 'book';
const _other = 'other';
const _hour = Duration(hours: 1);

PlayableBook _playable(String id) => PlayableBook(
  id: id,
  title: 'Title $id',
  files: [
    PlayableFile(index: 0, location: '/books/$id/1.mp3', duration: _hour),
  ],
);

/// A store that answers [lastPlayedBookId] and [load] as told and delegates
/// the rest; failures throw like a broken database.
final class _ScriptedStore implements PlaybackStore {
  _ScriptedStore(this.inner);

  final PlaybackStore inner;
  String? Function()? lastPlayed;
  SavedPlayback? Function(String id)? loaded;
  bool failLastPlayed = false;
  bool failLoad = false;
  int writes = 0;

  @override
  Future<String?> lastPlayedBookId() async {
    if (failLastPlayed) throw StateError('database is locked');
    final l = lastPlayed;
    return l == null ? inner.lastPlayedBookId() : l();
  }

  @override
  Future<SavedPlayback?> load(String bookId) async {
    if (failLoad) throw StateError('database is locked');
    final l = loaded;
    return l == null ? inner.load(bookId) : l(bookId);
  }

  @override
  Future<void> flush() => inner.flush();

  @override
  Future<void> markFinished(String bookId) {
    writes++;
    return inner.markFinished(bookId);
  }

  @override
  Future<void> markUnfinished(String bookId) {
    writes++;
    return inner.markUnfinished(bookId);
  }

  @override
  Future<void> recordPause(String bookId) {
    writes++;
    return inner.recordPause(bookId);
  }

  @override
  Future<void> recordPlayed(String bookId) {
    writes++;
    return inner.recordPlayed(bookId);
  }

  @override
  Future<void> savePosition(
    String bookId,
    int positionMs, {
    List<PlayedSpan> played = const [],
  }) {
    writes++;
    return inner.savePosition(bookId, positionMs, played: played);
  }

  @override
  Future<void> setSpeed(String bookId, double? speed) {
    writes++;
    return inner.setSpeed(bookId, speed);
  }
}

final class _Rig {
  _Rig() {
    source
      ..add(_playable(_book))
      ..add(_playable(_other));
    inner = FakePlaybackStore(clock, {
      _book: _hour.inMilliseconds,
      _other: _hour.inMilliseconds,
    });
    store = _ScriptedStore(inner);
    backend = FakeAudioBackend(clock, defaultDuration: _hour);
    engine = PlaybackEngine(
      backend: backend,
      store: store,
      source: source,
      clock: clock,
    );
  }

  final clock = FakeClock();
  final source = FakeBookSource();
  late final FakePlaybackStore inner;
  late final _ScriptedStore store;
  late final FakeAudioBackend backend;
  late final PlaybackEngine engine;

  PlaybackRestorer get restorer =>
      PlaybackRestorer(engine: engine, store: store);

  /// [id] was listened to up to [at] at [speed], then paused (the state a
  /// killed process leaves in the store).
  Future<void> listened(String id, Duration at, {double? speed}) async {
    await inner.recordPlayed(id);
    await inner.savePosition(id, at.inMilliseconds);
    await inner.setSpeed(id, speed);
    await inner.recordPause(id);
  }
}

void main() {
  test(
    'restores the last book paused at its saved position and speed',
    () async {
      final rig = _Rig();
      await rig.listened(_other, const Duration(minutes: 3));
      await rig.listened(_book, const Duration(minutes: 10), speed: 1.5);
      final before = await rig.inner.load(_book);

      expect(await rig.restorer.restore(), RestoreOutcome.restored);

      final state = rig.engine.state;
      expect(state.bookId, _book);
      expect(state.status, PlaybackStatus.ready);
      expect(state.isPlaying, isFalse);
      expect(state.position, const Duration(minutes: 10));
      expect(state.speed, 1.5);
      expect(rig.backend.status.playing, isFalse);
      // Nothing was written: the position, pause time and "last played"
      // order are as the killed process left them.
      expect(rig.store.writes, 0);
      expect(await rig.inner.load(_book), before);
      expect(await rig.inner.lastPlayedBookId(), _book);
    },
  );

  test(
    'the first play applies smart rewind for the time the process was dead',
    () async {
      final rig = _Rig();
      await rig.listened(_book, const Duration(minutes: 10));
      rig.clock.advance(const Duration(minutes: 5));

      await rig.restorer.restore();
      expect(rig.engine.state.position, const Duration(minutes: 10));
      await rig.engine.play();

      expect(rig.engine.state.status, PlaybackStatus.playing);
      // Five minutes paused: the standard table rewinds 10 s.
      expect(
        rig.engine.state.position,
        const Duration(minutes: 9, seconds: 50),
      );
    },
  );

  test('nothing is loaded when no book was ever played', () async {
    final rig = _Rig();
    expect(await rig.restorer.restore(), RestoreOutcome.noLastBook);
    expect(rig.engine.state, PlaybackState.initial);
    expect(rig.engine.loadRequested, isFalse);
  });

  test('nothing is loaded when the last book was deleted', () async {
    final rig = _Rig();
    rig.store.lastPlayed = () => 'deleted';
    rig.store.loaded = (_) => null;
    expect(await rig.restorer.restore(), RestoreOutcome.bookGone);
    expect(rig.engine.state.bookId, isNull);
    expect(rig.engine.loadRequested, isFalse);
  });

  test('nothing is loaded when the last book is marked finished', () async {
    final rig = _Rig();
    await rig.listened(_book, const Duration(minutes: 10));
    await rig.inner.markFinished(_book);
    // A store that still names it (the real one skips finished books).
    rig.store.lastPlayed = () => _book;
    expect(await rig.restorer.restore(), RestoreOutcome.finished);
    expect(rig.engine.state.bookId, isNull);
  });

  test('a finished last book falls back to the store\'s choice', () async {
    final rig = _Rig();
    await rig.listened(_other, const Duration(minutes: 3));
    await rig.listened(_book, const Duration(minutes: 10));
    await rig.inner.markFinished(_book);
    expect(await rig.restorer.restore(), RestoreOutcome.restored);
    expect(rig.engine.state.bookId, _other);
  });

  test(
    'a failing store read leaves the engine idle and does not throw',
    () async {
      final rig = _Rig();
      await rig.listened(_book, const Duration(minutes: 10));
      rig.store.failLastPlayed = true;
      expect(await rig.restorer.restore(), RestoreOutcome.storeFailed);
      rig.store
        ..failLastPlayed = false
        ..failLoad = true;
      expect(await rig.restorer.restore(), RestoreOutcome.storeFailed);
      expect(rig.engine.state, PlaybackState.initial);
    },
  );

  test('missing files show the error with Retry, as a tap would', () async {
    final rig = _Rig();
    await rig.listened(_book, const Duration(minutes: 10));
    rig.source.markMissing(_book, {0});
    expect(await rig.restorer.restore(), RestoreOutcome.restoredWithError);
    final state = rig.engine.state;
    expect(state.status, PlaybackStatus.error);
    expect(state.error?.kind, PlaybackErrorKind.missingFiles);
    expect(state.error?.canRetry, isTrue);
    expect(state.error?.position, const Duration(minutes: 10));
  });

  test('a book requested before the restore loads wins', () async {
    final rig = _Rig();
    await rig.listened(_book, const Duration(minutes: 10));
    final restoring = rig.restorer.restore();
    // The user taps another book while the store is being read.
    final tapped = rig.engine.load(_other);
    expect(await restoring, RestoreOutcome.superseded);
    await tapped;
    expect(rig.engine.state.bookId, _other);
  });

  test('a restore after a book was loaded does nothing', () async {
    final rig = _Rig();
    await rig.listened(_book, const Duration(minutes: 10));
    await rig.engine.load(_other);
    expect(await rig.restorer.restore(), RestoreOutcome.superseded);
    expect(rig.engine.state.bookId, _other);
  });

  test('no timer is left running after a restore (no sleep timer)', () async {
    final rig = _Rig();
    await rig.listened(_book, const Duration(minutes: 10));
    await rig.restorer.restore();
    expect(rig.clock.pendingTimers, 0);
  });
}
