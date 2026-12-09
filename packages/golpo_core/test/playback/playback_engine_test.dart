@Tags(['playback-engine'])
library;

import 'dart:async';
import 'dart:math';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

Duration _s(int s) => Duration(seconds: s);
Duration _m(int m) => Duration(minutes: m);

const _one = 'one'; // one file of 1:00:00
const _three = 'three'; // three files of 10:00, chapters per file
const _two = 'two'; // two files of 1:00:00

PlayableBook _book(String id, List<Duration> durations) => PlayableBook(
  id: id,
  title: 'Book $id',
  files: [
    for (var i = 0; i < durations.length; i++)
      PlayableFile(
        index: i,
        location: '/books/$id/${i + 1}.mp3',
        duration: durations[i],
      ),
  ],
);

/// Holds chosen backend calls until the test releases them.
final class Holds {
  Holds(FakeAudioBackend backend) {
    backend.gate = _gate;
  }

  final List<String> _toHold = [];
  final List<(BackendCall, Completer<void>)> pending = [];

  /// The next call named [name] waits for [release].
  void holdNext(String name) => _toHold.add(name);

  Future<void> _gate(BackendCall call) {
    if (!_toHold.remove(call.name)) return Future.value();
    final c = Completer<void>();
    pending.add((call, c));
    return c.future;
  }

  /// Lets the oldest held call named [name] take effect.
  Future<void> release(String name) async {
    final i = pending.indexWhere((p) => p.$1.name == name);
    expect(i, isNot(-1), reason: 'no held $name');
    pending.removeAt(i).$2.complete();
    await pumpEventQueue();
  }
}

/// An engine on fakes with three books.
final class Rig {
  Rig({Map<String, Duration> decoded = const {}, double defaultSpeed = 1.0}) {
    source
      ..add(_book(_one, [_m(60)]))
      ..add(_book(_three, [_m(10), _m(10), _m(10)]))
      ..add(_book(_two, [_m(60), _m(60)]));
    backend = FakeAudioBackend(
      clock,
      durations: {
        '/books/one/1.mp3': _m(60),
        for (var i = 1; i <= 3; i++) '/books/three/$i.mp3': _m(10),
        for (var i = 1; i <= 2; i++) '/books/two/$i.mp3': _m(60),
        ...decoded,
      },
    );
    store = FakePlaybackStore(clock, {
      _one: _m(60).inMilliseconds,
      _three: _m(30).inMilliseconds,
      _two: _m(120).inMilliseconds,
    });
    engine = PlaybackEngine(
      backend: backend,
      store: store,
      source: source,
      clock: clock,
      defaultSpeed: defaultSpeed,
    );
    engine.states.listen(states.add);
  }

  final clock = FakeClock();
  final source = FakeBookSource();
  late final FakeAudioBackend backend;
  late final FakePlaybackStore store;
  late final PlaybackEngine engine;
  final List<PlaybackState> states = [];

  PlaybackState get state => engine.state;

  Future<void> advance(Duration d) async {
    clock.advance(d);
    await pumpEventQueue();
  }

  Future<void> loadAndPlay(String id) async {
    await engine.load(id);
    await engine.play();
    await pumpEventQueue();
  }

  List<(String, int)> get writes => store.positionWrites;

  Future<int> storedMs(String id) async => (await store.load(id))!.positionMs;
}

void main() {
  group('load', () {
    test('starts idle', () {
      final rig = Rig();
      expect(rig.state.status, PlaybackStatus.idle);
      expect(rig.state.bookId, isNull);
      expect(rig.state.total, Duration.zero);
    });

    test('goes loading then ready at 0:00 for a new book, paused', () async {
      final rig = Rig();
      await rig.engine.load(_three);
      await pumpEventQueue();
      expect(rig.states.first.status, PlaybackStatus.loading);
      expect(rig.states.first.bookId, _three);
      final s = rig.state;
      expect(s.status, PlaybackStatus.ready);
      expect(s.bookId, _three);
      expect(s.book!.id, _three);
      expect(s.position, Duration.zero);
      expect(s.total, _m(30));
      expect(s.fileIndex, 0);
      expect(s.chapter!.index, 0);
      expect(s.speed, 1.0);
      expect(s.error, isNull);
      expect(rig.backend.status.playing, isFalse);
      expect(rig.backend.callsNamed('load').single.args.skip(1), [
        0,
        Duration.zero,
      ]);
    });

    test(
      'restores the saved position across files and the book speed',
      () async {
        final rig = Rig();
        await rig.store.savePosition(_three, _m(25).inMilliseconds);
        await rig.store.setSpeed(_three, 1.5);
        await rig.engine.load(_three);
        expect(rig.state.position, _m(25));
        expect(rig.state.fileIndex, 2);
        expect(rig.state.chapter!.index, 2);
        expect(rig.state.speed, 1.5);
        expect(rig.backend.speed, 1.5);
        expect(rig.backend.callsNamed('load').single.args.skip(1), [2, _m(5)]);
      },
    );

    test('a book without its own speed uses the default speed', () async {
      final rig = Rig(defaultSpeed: 1.25);
      await rig.engine.load(_one);
      expect(rig.state.speed, 1.25);
      expect(rig.backend.speed, 1.25);
    });

    test('decoded durations correct the timeline at load', () async {
      final rig = Rig(decoded: {'/books/three/1.mp3': _m(11)});
      await rig.engine.load(_three);
      expect(rig.state.total, _m(31));
      expect(rig.state.timeline!.fileStart(1), _m(11));
    });

    test('an unknown book is a typed error', () async {
      final rig = Rig();
      await rig.engine.load('nope');
      expect(rig.state.status, PlaybackStatus.error);
      expect(rig.state.error!.kind, PlaybackErrorKind.unknownBook);
      expect(rig.state.error!.bookId, 'nope');
    });

    test('missing files reported by the source name the first file', () async {
      final rig = Rig()..source.markMissing(_three, {1, 2});
      await rig.engine.load(_three);
      expect(rig.state.status, PlaybackStatus.error);
      expect(rig.state.error!.kind, PlaybackErrorKind.missingFiles);
      expect(rig.state.error!.fileIndex, 1);
    });

    test('a book the store does not know is an unknownBook error', () async {
      final rig = Rig();
      rig.source.add(_book('orphan', [_m(1)]));
      await rig.engine.load('orphan');
      expect(rig.state.error!.kind, PlaybackErrorKind.unknownBook);
    });

    test('a failed load unloads the previous book from the backend', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      await rig.advance(_s(3));
      await rig.engine.load('nope');
      await pumpEventQueue();
      expect(rig.backend.status, BackendStatus.idle);
      expect(await rig.storedMs(_one), _s(3).inMilliseconds);
      await rig.engine.play();
      expect(rig.backend.callsNamed('play'), hasLength(1));
    });

    test(
      'a missing first file fails in the backend with fileMissing',
      () async {
        final rig = Rig();
        rig.backend.missingLocations.add('/books/three/1.mp3');
        await rig.engine.load(_three);
        expect(rig.state.status, PlaybackStatus.error);
        expect(rig.state.error!.kind, PlaybackErrorKind.fileMissing);
        expect(rig.state.error!.fileIndex, 0);
        expect(rig.state.error!.fileLocation, '/books/three/1.mp3');
      },
    );
  });

  group('play and pause', () {
    test('play starts at the saved position and advances', () async {
      final rig = Rig();
      await rig.store.savePosition(_one, (_m(12) + _s(34)).inMilliseconds);
      await rig.loadAndPlay(_one);
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, _m(12) + _s(34));
      await rig.advance(_s(2));
      expect(rig.state.position, _m(12) + _s(36));
      expect((await rig.store.load(_one))!.lastPlayedAt, isNotNull);
    });

    test('pause keeps and saves the position, then resume continues', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      await rig.advance(_s(7));
      await rig.engine.pause();
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.paused);
      expect(rig.state.position, _s(7));
      expect(rig.backend.status.playing, isFalse);
      expect(await rig.storedMs(_one), _s(7).inMilliseconds);
      expect(rig.store.flushCount, greaterThan(0));
      await rig.advance(_m(5));
      expect(rig.state.position, _s(7));
      await rig.engine.play();
      await rig.advance(_s(1));
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, _s(8));
    });

    test('play and pause are idempotent', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      await rig.engine.play();
      expect(rig.backend.callsNamed('play'), hasLength(1));
      await rig.engine.pause();
      await rig.engine.pause();
      expect(rig.backend.callsNamed('pause'), hasLength(1));
      expect(rig.state.status, PlaybackStatus.paused);
    });

    test('commands without a book do nothing', () async {
      final rig = Rig();
      await rig.engine.play();
      await rig.engine.pause();
      await rig.engine.seek(_m(1));
      expect(rig.backend.calls, isEmpty);
      expect(rig.state.status, PlaybackStatus.idle);
    });

    test('pause before the first play stays ready', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.pause();
      expect(rig.state.status, PlaybackStatus.ready);
    });

    test('buffering keeps the play intent and the position', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      await rig.advance(_s(1));
      rig.backend.simulateBuffering(true);
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.buffering);
      await rig.advance(_s(5));
      expect(rig.state.position, _s(1));
      rig.backend.simulateBuffering(false);
      await rig.advance(_s(1));
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, _s(2));
    });

    test('playback runs to the end, completes and saves the end', () async {
      final rig = Rig();
      await rig.engine.load(_three);
      await rig.engine.seek(_m(30) - _s(2));
      await rig.engine.play();
      await rig.advance(_s(3));
      expect(rig.state.status, PlaybackStatus.completed);
      expect(rig.state.position, _m(30));
      expect(await rig.storedMs(_three), _m(30).inMilliseconds);
      await rig.engine.play();
      expect(rig.state.status, PlaybackStatus.completed);
      expect(rig.backend.callsNamed('play'), hasLength(1));
      await rig.engine.seek(_m(1));
      expect(rig.state.status, PlaybackStatus.paused);
      expect(rig.state.position, _m(1));
    });
  });

  group('seek', () {
    test('while paused moves and stays paused', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      await rig.engine.pause();
      await rig.engine.seek(_m(10));
      await pumpEventQueue();
      expect(rig.state.position, _m(10));
      expect(rig.state.status, PlaybackStatus.paused);
      expect(await rig.storedMs(_one), _m(10).inMilliseconds);
    });

    test('while playing continues from the target', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      await rig.engine.seek(_m(30));
      expect(rig.state.position, _m(30));
      expect(rig.state.status, PlaybackStatus.playing);
      await rig.advance(_s(1));
      expect(rig.state.position, _m(30) + _s(1));
    });

    test('is clamped to the start and the end', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.seek(-_m(5));
      expect(rig.state.position, Duration.zero);
      await rig.engine.seek(_m(90));
      expect(rig.state.position, _m(60));
      expect(rig.backend.callsNamed('seek').last.args, [0, _m(60)]);
    });

    test('maps across files through the timeline', () async {
      final rig = Rig();
      await rig.loadAndPlay(_three);
      await rig.engine.seek(_m(25));
      expect(rig.backend.callsNamed('seek').single.args, [2, _m(5)]);
      expect(rig.state.fileIndex, 2);
      expect(rig.state.chapter!.index, 2);
      await rig.engine.seek(_m(3));
      expect(rig.backend.callsNamed('seek').last.args, [0, _m(3)]);
      expect(rig.state.fileIndex, 0);
    });

    test('plays across files without resetting the position', () async {
      final rig = Rig();
      await rig.engine.load(_three);
      await rig.engine.seek(_m(10) - _s(1));
      await rig.engine.play();
      await pumpEventQueue();
      final from = rig.states.length;
      await rig.advance(_s(3));
      expect(rig.state.fileIndex, 1);
      expect(rig.state.position, _m(10) + _s(2));
      final seen = [for (final s in rig.states.skip(from)) s.position];
      for (var i = 1; i < seen.length; i++) {
        expect(seen[i], greaterThanOrEqualTo(seen[i - 1]));
      }
    });
  });

  group('duration corrections', () {
    test('keep the audio where it is and shift later positions', () async {
      final rig = Rig();
      await rig.engine.load(_three);
      await rig.engine.seek(_m(15));
      await rig.engine.play();
      rig.backend.reportDuration(0, _m(12));
      await pumpEventQueue();
      expect(rig.backend.currentIndex, 1);
      expect(rig.backend.position, _m(5));
      expect(rig.state.total, _m(32));
      expect(rig.state.position, _m(17));
      expect(rig.state.timeline!.fileStart(1), _m(12));
    });

    test('of a later file update the total only', () async {
      final rig = Rig();
      await rig.loadAndPlay(_three);
      await rig.advance(_s(1));
      rig.backend.reportDuration(2, _m(9));
      await pumpEventQueue();
      expect(rig.state.total, _m(29));
      expect(rig.state.position, _s(1));
    });
  });

  group('races', () {
    test('play during load plays the loaded book once ready', () async {
      final rig = Rig();
      final holds = Holds(rig.backend)..holdNext('load');
      final load = rig.engine.load(_one);
      final play = rig.engine.play();
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.loading);
      expect(rig.backend.callsNamed('play'), isEmpty);
      await holds.release('load');
      await Future.wait([load, play]);
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.backend.calls.map((c) => c.name), [
        'setSpeed',
        'load',
        'play',
      ]);
      expect(rig.backend.maxCallsInFlight, 1);
    });

    test(
      'seek during seek: the newest target wins, middle ones skip',
      () async {
        final rig = Rig();
        await rig.loadAndPlay(_one);
        final holds = Holds(rig.backend)..holdNext('seek');
        final first = rig.engine.seek(_m(10));
        await pumpEventQueue();
        expect(rig.state.position, _m(10));
        final second = rig.engine.seek(_m(20));
        final third = rig.engine.seek(_m(30));
        expect(rig.state.position, _m(30));
        // The backend still plays near 0:00; its ticks must not show.
        await rig.advance(_s(2));
        expect(rig.state.position, _m(30));
        await holds.release('seek');
        await Future.wait([first, second, third]);
        expect(rig.backend.callsNamed('seek').map((c) => c.args[1]), [
          _m(10),
          _m(30),
        ]);
        expect(rig.state.position, _m(30));
        expect(rig.state.status, PlaybackStatus.playing);
        expect(rig.backend.maxCallsInFlight, 1);
        await rig.advance(_s(1));
        expect(rig.state.position, _m(30) + _s(1));
      },
    );

    test('pause while a seek is in flight pauses at the target', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      await rig.advance(_s(4));
      final holds = Holds(rig.backend)..holdNext('seek');
      final seek = rig.engine.seek(_m(30));
      final pause = rig.engine.pause();
      await rig.advance(_s(2));
      expect(rig.state.position, _m(30));
      expect(rig.state.status, PlaybackStatus.playing);
      await holds.release('seek');
      await Future.wait([seek, pause]);
      await pumpEventQueue();
      expect(rig.backend.calls.map((c) => c.name).skip(3), ['seek', 'pause']);
      expect(rig.state.status, PlaybackStatus.paused);
      expect(rig.state.position, _m(30));
      expect(await rig.storedMs(_one), _m(30).inMilliseconds);
      expect(rig.backend.maxCallsInFlight, 1);
    });

    test('a slow pause cannot drag a requested seek target back', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      final holds = Holds(rig.backend)..holdNext('pause');
      final pause = rig.engine.pause();
      final seek = rig.engine.seek(_m(40));
      expect(rig.state.position, _m(40));
      await holds.release('pause');
      expect(rig.state.position, _m(40));
      await Future.wait([pause, seek]);
      expect(rig.state.position, _m(40));
      expect(rig.state.status, PlaybackStatus.paused);
    });

    test('load of B while A loads: A is cancelled, B wins', () async {
      final rig = Rig();
      final holds = Holds(rig.backend)..holdNext('load');
      final a = rig.engine.load(_one);
      await pumpEventQueue();
      final b = rig.engine.load(_three);
      final playA = rig.engine.play(); // requested for B: after load(B)
      await holds.release('load');
      await Future.wait([a, b, playA]);
      expect(rig.state.bookId, _three);
      expect(rig.state.status, PlaybackStatus.playing);
      expect(
        rig.states.where(
          (s) => s.bookId == _one && s.status != PlaybackStatus.loading,
        ),
        isEmpty,
      );
      expect(rig.backend.callsNamed('load'), hasLength(2));
      expect(rig.backend.maxCallsInFlight, 1);
    });

    test('commands queued for A before a load of B are dropped', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      final holds = Holds(rig.backend)..holdNext('seek');
      final seek = rig.engine.seek(_m(5));
      final play = rig.engine.play();
      final b = rig.engine.load(_three);
      await holds.release('seek');
      await Future.wait([seek, play, b]);
      expect(rig.backend.callsNamed('play'), isEmpty);
      expect(rig.state.bookId, _three);
      expect(rig.state.status, PlaybackStatus.ready);
      expect(await rig.storedMs(_one), _m(5).inMilliseconds);
    });

    test('a load superseded before the backend never touches it', () async {
      final rig = Rig();
      final a = rig.engine.load(_one);
      final b = rig.engine.load(_two);
      await Future.wait([a, b]);
      expect(rig.backend.callsNamed('load').single.args.first, [
        const BackendSource('/books/two/1.mp3'),
        const BackendSource('/books/two/2.mp3'),
      ]);
      expect(rig.state.bookId, _two);
    });

    test('switching books saves A under A and ignores late A events', () async {
      final rig = Rig();
      await rig.store.savePosition(_three, _m(12).inMilliseconds);
      await rig.loadAndPlay(_one);
      await rig.advance(_s(3));
      final holds = Holds(rig.backend)..holdNext('pause');
      final b = rig.engine.load(_three);
      // A keeps playing until its pause lands; nothing of it may show.
      await rig.advance(_s(6));
      expect(rig.state.position, _s(3));
      await holds.release('pause');
      await b;
      await pumpEventQueue();
      expect(await rig.storedMs(_one), _s(9).inMilliseconds);
      expect(rig.state.bookId, _three);
      expect(rig.state.position, _m(12));
      expect(rig.writes.where((w) => w.$1 == _three).map((w) => w.$2), [
        _m(12).inMilliseconds,
      ]);
      expect(rig.store.flushCount, greaterThan(0));
    });

    test('an error of A during the load of B is not shown for B', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      final holds = Holds(rig.backend)..holdNext('load');
      final b = rig.engine.load(_three);
      await pumpEventQueue();
      rig.backend.injectError(
        const BackendError(BackendErrorKind.decode, fileIndex: 0),
      );
      await holds.release('load');
      await b;
      expect(rig.state.bookId, _three);
      expect(rig.state.status, PlaybackStatus.ready);
      expect(rig.state.error, isNull);
    });
  });

  group('position saving', () {
    test('saves every 5 seconds while playing, not while paused', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      await rig.advance(const Duration(milliseconds: 4900));
      expect(rig.writes, isEmpty);
      await rig.advance(const Duration(milliseconds: 100));
      expect(rig.writes, [(_one, 5000)]);
      await rig.advance(_s(10));
      expect(rig.writes.map((w) => w.$2), [5000, 10000, 15000]);
      await rig.engine.pause();
      await pumpEventQueue();
      final count = rig.writes.length;
      await rig.advance(_m(1));
      expect(rig.writes, hasLength(count));
    });

    test('saves at least every 5 seconds of audio at higher speed', () async {
      final rig = Rig();
      await rig.store.setSpeed(_one, 2.0);
      await rig.loadAndPlay(_one);
      await rig.advance(const Duration(milliseconds: 2500));
      expect(rig.writes, [(_one, 5000)]);
    });

    test('dispose saves, flushes, closes and nothing happens after', () async {
      final rig = Rig();
      var done = false;
      rig.engine.states.listen(null, onDone: () => done = true);
      await rig.loadAndPlay(_one);
      await rig.advance(_s(3));
      await rig.engine.dispose();
      expect(done, isTrue);
      expect(rig.backend.status.playing, isFalse);
      expect(await rig.storedMs(_one), _s(3).inMilliseconds);
      expect(rig.store.flushCount, greaterThan(0));
      final writes = rig.writes.length;
      final calls = rig.backend.calls.length;
      final last = rig.engine.state;
      await rig.advance(_m(1));
      await rig.engine.play();
      await rig.engine.seek(_m(2));
      await rig.engine.load(_three);
      await rig.engine.dispose();
      expect(rig.writes, hasLength(writes));
      expect(rig.backend.calls, hasLength(calls));
      expect(rig.engine.state, last);
      expect(rig.clock.pendingTimers, 0);
    });

    test('dispose after the backend was disposed still saves', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      await rig.advance(_s(4));
      await rig.backend.dispose();
      await rig.engine.dispose();
      expect(await rig.storedMs(_one), _s(4).inMilliseconds);
    });

    test('dispose during a held command waits and drops the queue', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      final holds = Holds(rig.backend)..holdNext('seek');
      final seek = rig.engine.seek(_m(3));
      final play = rig.engine.play();
      final disposed = rig.engine.dispose();
      await holds.release('seek');
      await Future.wait([seek, play, disposed]);
      expect(rig.backend.callsNamed('play'), isEmpty);
      expect(await rig.storedMs(_one), _m(3).inMilliseconds);
    });
  });

  group('errors', () {
    test('a backend error while playing is a typed error state', () async {
      final rig = Rig();
      await rig.loadAndPlay(_three);
      await rig.advance(_s(2));
      rig.backend.injectError(
        const BackendError(BackendErrorKind.decode, fileIndex: 0),
      );
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.error);
      expect(rig.state.error!.kind, PlaybackErrorKind.decode);
      expect(rig.state.error!.fileLocation, '/books/three/1.mp3');
      expect(await rig.storedMs(_three), _s(2).inMilliseconds);
      await rig.engine.play();
      expect(rig.state.status, PlaybackStatus.error);
    });

    test('a later load recovers', () async {
      final rig = Rig();
      await rig.loadAndPlay(_three);
      rig.backend.injectError(const BackendError(BackendErrorKind.unknown));
      await pumpEventQueue();
      await rig.engine.load(_one);
      expect(rig.state.status, PlaybackStatus.ready);
      expect(rig.state.error, isNull);
      await rig.engine.play();
      expect(rig.state.status, PlaybackStatus.playing);
    });

    test('a seek retries out of the error state', () async {
      final rig = Rig();
      await rig.loadAndPlay(_three);
      rig.backend.injectError(const BackendError(BackendErrorKind.unknown));
      await pumpEventQueue();
      await rig.engine.seek(_m(1));
      expect(rig.state.status, PlaybackStatus.paused);
      expect(rig.state.error, isNull);
    });

    test('a failing store never breaks playback', () async {
      final rig = Rig();
      final store = _FailingStore(rig.store);
      final engine = PlaybackEngine(
        backend: rig.backend,
        store: store,
        source: rig.source,
        clock: rig.clock,
      );
      await engine.load(_one);
      store.failing = true;
      await engine.play();
      await rig.advance(_s(6));
      await engine.pause();
      await engine.seek(_m(2));
      await pumpEventQueue();
      expect(engine.state.status, PlaybackStatus.paused);
      expect(engine.state.position, _m(2));
      expect(store.failures, greaterThan(0));
      await engine.dispose();
    });
  });

  test('random command sequences keep the invariants', () async {
    final random = Random(20261209);
    final rig = Rig();
    final holds = Holds(rig.backend);
    const books = [_one, _three, _two];
    final totals = {_one: _m(60), _three: _m(30), _two: _m(120)};
    final pending = <Future<void>>[];
    var last = '';
    Duration? lastSeek;
    var lastPosition = Duration.zero;
    String? lastBook;

    void check({required bool moved}) {
      final s = rig.state;
      expect(rig.backend.maxCallsInFlight, lessThanOrEqualTo(1));
      expect(s.position, greaterThanOrEqualTo(Duration.zero));
      expect(s.position, lessThanOrEqualTo(s.total));
      if (!moved && s.bookId == lastBook && s.bookId != null) {
        expect(s.position, greaterThanOrEqualTo(lastPosition), reason: '$s');
      }
      lastPosition = s.position;
      lastBook = s.bookId;
      for (final (id, ms) in rig.writes) {
        expect(ms, lessThanOrEqualTo(totals[id]!.inMilliseconds));
      }
    }

    Future<void> issue(int kind) async {
      switch (kind) {
        case 0:
          last = 'load:${books[random.nextInt(3)]}';
          pending.add(rig.engine.load(last.substring(5)));
        case 1:
          last = 'play';
          pending.add(rig.engine.play());
        case 2:
          last = 'pause';
          pending.add(rig.engine.pause());
        default:
          last = 'seek';
          lastSeek = Duration(seconds: random.nextInt(8000) - 600);
          pending.add(rig.engine.seek(lastSeek!));
      }
    }

    for (var step = 0; step < 600; step++) {
      final roll = random.nextInt(10);
      var moved = false;
      if (roll < 4) {
        if (random.nextBool()) {
          holds.holdNext(
            const ['load', 'play', 'pause', 'seek'][random.nextInt(4)],
          );
        }
        final kind = random.nextInt(5);
        moved = kind == 0 || kind >= 3;
        await issue(kind.clamp(0, 3));
      } else if (roll < 7) {
        rig.clock.advance(Duration(milliseconds: random.nextInt(4000)));
      } else if (holds.pending.isNotEmpty) {
        final p = holds.pending.removeAt(random.nextInt(holds.pending.length));
        p.$2.complete();
        // Holding a call lets queued seeks and loads land when it is freed.
        moved = true;
      }
      await pumpEventQueue();
      check(moved: moved || holds.pending.isNotEmpty);
    }

    // A final command, then let everything land without time passing.
    await issue(random.nextInt(4));
    holds._toHold.clear();
    while (holds.pending.isNotEmpty) {
      holds.pending.removeAt(0).$2.complete();
      await pumpEventQueue();
    }
    await Future.wait(pending);
    await pumpEventQueue();
    check(moved: true);
    final s = rig.state;
    // The sequence must have exercised every command (not vacuous).
    for (final name in ['load', 'play', 'pause', 'seek']) {
      expect(rig.backend.callsNamed(name).length, greaterThan(10));
    }
    switch (last.split(':').first) {
      case 'load':
        expect(s.bookId, last.substring(5));
        expect(s.status, PlaybackStatus.ready);
      case 'play':
        if (s.bookId != null) {
          expect(
            s.status,
            isIn([PlaybackStatus.playing, PlaybackStatus.completed]),
          );
        }
      case 'pause':
        expect(s.isPlaying, isFalse);
      case 'seek':
        if (s.timeline != null) {
          expect(s.position, s.timeline!.clampPosition(lastSeek!));
        }
    }
  });
}

/// Delegates to a fake store, throwing from every write while [failing].
final class _FailingStore implements PlaybackStore {
  _FailingStore(this._inner);

  final PlaybackStore _inner;
  bool failing = false;
  int failures = 0;

  Future<void> _write(Future<void> Function() run) async {
    if (failing) {
      failures++;
      throw StateError('disk full');
    }
    await run();
  }

  @override
  Future<SavedPlayback?> load(String bookId) => _inner.load(bookId);

  @override
  Future<String?> lastPlayedBookId() => _inner.lastPlayedBookId();

  @override
  Future<void> savePosition(String bookId, int positionMs) =>
      _write(() => _inner.savePosition(bookId, positionMs));

  @override
  Future<void> flush() => _write(_inner.flush);

  @override
  Future<void> markFinished(String bookId) =>
      _write(() => _inner.markFinished(bookId));

  @override
  Future<void> markUnfinished(String bookId) =>
      _write(() => _inner.markUnfinished(bookId));

  @override
  Future<void> recordPause(String bookId) =>
      _write(() => _inner.recordPause(bookId));

  @override
  Future<void> recordPlayed(String bookId) =>
      _write(() => _inner.recordPlayed(bookId));

  @override
  Future<void> setSpeed(String bookId, double? speed) =>
      _write(() => _inner.setSpeed(bookId, speed));
}
