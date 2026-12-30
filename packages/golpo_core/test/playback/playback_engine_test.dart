@Tags(['playback-engine'])
library;

import 'dart:async';
import 'dart:math';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

Duration _s(int s) => Duration(seconds: s);
Duration _m(int m) => Duration(minutes: m);

const _chap = 'chap'; // two files of 10:00, chapters at 0, 4:00, 10:00, 15:00
const _one = 'one'; // one file of 1:00:00
const _three = 'three'; // three files of 10:00, chapters per file
const _two = 'two'; // two files of 1:00:00

PlayableBook _chapterBook() => PlayableBook(
  id: _chap,
  title: 'Book $_chap',
  files: [
    for (var i = 0; i < 2; i++)
      PlayableFile(
        index: i,
        location: '/books/$_chap/${i + 1}.mp3',
        duration: _m(10),
      ),
  ],
  chapters: [
    for (final (i, start) in [0, 4, 10, 15].indexed)
      PlayableChapter(
        index: i,
        title: 'Chapter ${i + 1}',
        start: _m(start),
        end: _m(const [4, 10, 15, 20][i]),
      ),
  ],
);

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
  Rig({
    Map<String, Duration> decoded = const {},
    double defaultSpeed = 1.0,
    PlaybackSettingsStore? settings,
    PlaybackCapabilities capabilities = PlaybackCapabilities.android,
    double maxVolume = 3.0,
    FakeClock? clock,
    FakePlaybackStore? store,
  }) : clock = clock ?? FakeClock() {
    this.settings =
        settings ??
        InMemoryPlaybackSettingsStore(PlaybackSpeed.of(defaultSpeed));
    source
      ..add(_chapterBook())
      ..add(_book(_one, [_m(60)]))
      ..add(_book(_three, [_m(10), _m(10), _m(10)]))
      ..add(_book(_two, [_m(60), _m(60)]));
    backend = FakeAudioBackend(
      this.clock,
      durations: {
        for (var i = 1; i <= 2; i++) '/books/chap/$i.mp3': _m(10),
        '/books/one/1.mp3': _m(60),
        for (var i = 1; i <= 3; i++) '/books/three/$i.mp3': _m(10),
        for (var i = 1; i <= 2; i++) '/books/two/$i.mp3': _m(60),
        ...decoded,
      },
      maxVolume: maxVolume,
    );
    this.store =
        store ??
        FakePlaybackStore(this.clock, {
          _chap: 0,
          _one: _m(60).inMilliseconds,
          _three: _m(30).inMilliseconds,
          _two: _m(120).inMilliseconds,
        });
    engine = PlaybackEngine(
      backend: backend,
      store: this.store,
      source: source,
      clock: this.clock,
      capabilities: capabilities,
      defaultSpeed: defaultSpeed,
      settings: this.settings,
    );
    engine.states.listen(states.add);
  }

  final FakeClock clock;
  final source = FakeBookSource();
  late final PlaybackSettingsStore settings;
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
        expect(rig.state.error!.fileName, '1.mp3');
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
      await rig.advance(_s(5));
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
      await rig.settings.setAutoPlayNext(on: false);
      await rig.engine.load(_three);
      await rig.engine.seek(_m(30) - _s(2));
      await rig.engine.play();
      await rig.advance(_s(3));
      expect(rig.state.status, PlaybackStatus.completed);
      expect(rig.state.position, _m(30));
      expect(await rig.storedMs(_three), _m(30).inMilliseconds);
      expect((await rig.store.load(_three))!.finished, isTrue);
      await rig.engine.seek(_m(1));
      expect(rig.state.status, PlaybackStatus.paused);
      expect(rig.state.position, _m(1));
      expect((await rig.store.load(_three))!.finished, isFalse);
    });

    test('play after the end replays from 0:00 and clears finished', () async {
      final rig = Rig();
      await rig.settings.setAutoPlayNext(on: false);
      await rig.engine.load(_three);
      await rig.engine.seek(_m(30) - _s(2));
      await rig.engine.play();
      await rig.advance(_s(3));
      expect(rig.state.status, PlaybackStatus.completed);
      await rig.engine.play();
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, Duration.zero);
      expect((await rig.store.load(_three))!.finished, isFalse);
    });

    test('the queue head starts before the next book of the folder', () async {
      final rig = Rig();
      rig.engine.queue.add(_two);
      await rig.engine.load(_three);
      await rig.engine.seek(_m(30) - _s(2));
      await rig.engine.play();
      await rig.advance(_s(3));
      await pumpEventQueue();
      expect(rig.state.bookId, _two);
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.engine.queue.isEmpty, isTrue);
    });

    test('auto-play follows the folder when the queue is empty', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.seek(_m(60) - _s(2));
      await rig.engine.play();
      await rig.advance(_s(3));
      await pumpEventQueue();
      expect(rig.state.bookId, _three);
      expect((await rig.store.load(_one))!.finished, isTrue);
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

  group('missing and corrupt files', () {
    String loc(int i) => '/books/$_three/${i + 1}.mp3';

    /// `three` loaded (not playing) at [at], with the files [missing] gone
    /// from the backend's disk.
    Future<Rig> loadedAt(Duration at, {Set<int> missing = const {}}) async {
      final rig = Rig();
      await rig.store.savePosition(_three, at.inMilliseconds);
      for (final i in missing) {
        rig.backend.missingLocations.add(loc(i));
      }
      await rig.engine.load(_three);
      await pumpEventQueue();
      return rig;
    }

    test('display names carry no directories', () {
      expect(fileDisplayName('/books/a/01 Intro.mp3'), '01 Intro.mp3');
      expect(fileDisplayName(r'C:\books\a\x.m4b'), 'x.m4b');
      expect(
        fileDisplayName('https://h/p/My%20File.mp3?token=1#t'),
        'My File.mp3',
      );
      expect(fileDisplayName('plain.mp3'), 'plain.mp3');
      expect(fileDisplayName('/books/a/100%.mp3'), '100%.mp3');
    });

    test('a file failing mid-playback says which, what and where', () async {
      final rig = Rig();
      await rig.store.savePosition(_three, _m(12).inMilliseconds);
      await rig.loadAndPlay(_three);
      await rig.advance(_s(30));
      rig.backend.injectError(
        const BackendError(BackendErrorKind.decode, fileIndex: 1),
      );
      await pumpEventQueue();
      final e = rig.state.error!;
      expect(rig.state.status, PlaybackStatus.error);
      expect(e.kind, PlaybackErrorKind.decode);
      expect(e.bookId, _three);
      expect(e.bookTitle, 'Book three');
      expect(e.fileIndex, 1);
      expect(e.fileName, '2.mp3');
      expect(e.fileName, isNot(contains('/')));
      expect(e.position, _m(12) + _s(30));
      expect(e.actions, [
        PlaybackErrorAction.retry,
        PlaybackErrorAction.skipFile,
      ]);
      expect(await rig.storedMs(_three), (_m(12) + _s(30)).inMilliseconds);
      expect(rig.backend.status.playing, isFalse);
    });

    test('an interruption offers retry only', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      rig.backend.injectError(
        const BackendError(BackendErrorKind.interrupted, fileIndex: 0),
      );
      await pumpEventQueue();
      expect(rig.state.error!.actions, [PlaybackErrorAction.retry]);
    });

    test('a bad file at a boundary stops at the end of the last good '
        'audio, saved', () async {
      final rig = Rig();
      rig.backend.missingLocations.add(loc(1));
      await rig.store.savePosition(_three, (_m(10) - _s(5)).inMilliseconds);
      await rig.loadAndPlay(_three);
      await rig.advance(_s(10));
      expect(rig.state.status, PlaybackStatus.error);
      expect(rig.state.error!.kind, PlaybackErrorKind.fileMissing);
      expect(rig.state.error!.fileIndex, 1);
      expect(rig.state.error!.position, _m(10));
      expect(rig.state.position, _m(10));
      expect(rig.store.durablePositions[_three], _m(10).inMilliseconds);
      await rig.advance(_m(5));
      expect(rig.state.position, _m(10));
    });

    test('a file missing at load keeps the position and fails the same '
        'way on every retry', () async {
      final rig = await loadedAt(_m(12), missing: {1});
      final first = rig.state.error!;
      expect(rig.state.status, PlaybackStatus.error);
      expect(first.fileIndex, 1);
      expect(first.position, _m(12));
      expect(first.canSkip, isTrue);
      expect(await rig.storedMs(_three), _m(12).inMilliseconds);
      for (var i = 0; i < 3; i++) {
        await rig.engine.retry();
        expect(rig.state.status, PlaybackStatus.error);
        expect(rig.state.error, first);
      }
      // One backend load, and one seek per retry: nothing retries by itself.
      expect(rig.backend.callsNamed('load'), hasLength(1));
      expect(rig.backend.callsNamed('seek'), hasLength(3));
      expect(await rig.storedMs(_three), _m(12).inMilliseconds);
    });

    test('retry plays from the saved position once the file is back', () async {
      final rig = await loadedAt(_m(12), missing: {1});
      rig.backend.missingLocations.clear();
      await rig.engine.retry();
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.error, isNull);
      expect(rig.state.position, _m(12));
      expect(rig.backend.status.isSounding, isTrue);
    });

    test('retry asks the source first: still missing means no backend '
        'call', () async {
      final rig = await loadedAt(_m(12), missing: {1});
      rig.source.markMissing(_three, {1});
      final first = rig.state.error;
      final seeks = rig.backend.callsNamed('seek').length;
      await rig.engine.retry();
      expect(rig.state.error, first);
      expect(rig.backend.callsNamed('seek'), hasLength(seeks));
      rig.source.markMissing(_three, {});
      rig.backend.missingLocations.clear();
      await rig.engine.retry();
      expect(rig.state.status, PlaybackStatus.playing);
    });

    test('a corrupt file is retried through the backend', () async {
      final rig = Rig();
      await rig.store.savePosition(_three, _m(12).inMilliseconds);
      await rig.loadAndPlay(_three);
      rig.backend.injectError(
        const BackendError(BackendErrorKind.decode, fileIndex: 1),
      );
      await pumpEventQueue();
      await rig.engine.retry();
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, _m(12));
    });

    test('skip in the middle jumps the timeline past the file', () async {
      final rig = await loadedAt(_m(5), missing: {1});
      await rig.engine.play();
      await rig.advance(_m(5) + _s(1));
      expect(rig.state.error!.fileIndex, 1);
      expect(rig.state.position, _m(10));
      await rig.engine.skipFile();
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.error, isNull);
      expect(rig.state.fileIndex, 2);
      expect(rig.state.position, _m(20));
      expect(await rig.storedMs(_three), _m(20).inMilliseconds);
      await rig.advance(_s(5));
      expect(rig.state.position, _m(20) + _s(5));
      // Nothing inside the skipped file was ever reported or saved.
      for (final (_, ms) in rig.writes) {
        expect(
          ms <= _m(10).inMilliseconds || ms >= _m(20).inMilliseconds,
          isTrue,
          reason: '$ms',
        );
      }
    });

    test('skip at the first file', () async {
      final rig = await loadedAt(Duration.zero, missing: {0});
      expect(rig.state.error!.fileIndex, 0);
      await rig.engine.skipFile();
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.fileIndex, 1);
      expect(rig.state.position, _m(10));
    });

    test('the last file offers no skip and ignores one', () async {
      final rig = await loadedAt(_m(25), missing: {2});
      final e = rig.state.error!;
      expect(e.fileIndex, 2);
      expect(e.canSkip, isFalse);
      expect(e.actions, [PlaybackErrorAction.retry]);
      final seeks = rig.backend.callsNamed('seek').length;
      await rig.engine.skipFile();
      expect(rig.state.status, PlaybackStatus.error);
      expect(rig.state.error, e);
      expect(rig.backend.callsNamed('seek'), hasLength(seeks));
    });

    test('seeking into a bad range errors, seeking out recovers', () async {
      final rig = Rig();
      await rig.store.savePosition(_three, 0);
      await rig.loadAndPlay(_three);
      rig.backend.missingLocations.add(loc(1));
      await rig.engine.seek(_m(15));
      expect(rig.state.status, PlaybackStatus.error);
      expect(rig.state.error!.fileIndex, 1);
      expect(rig.state.error!.position, _m(15));
      await rig.engine.seek(_m(2));
      expect(rig.state.status, PlaybackStatus.paused);
      expect(rig.state.error, isNull);
      expect(rig.state.position, _m(2));
    });

    test('after a skip the listener can seek back and meet the error '
        'again', () async {
      final rig = await loadedAt(_m(5), missing: {1});
      await rig.engine.seek(_m(15));
      await rig.engine.skipFile();
      expect(rig.state.position, _m(20));
      await rig.engine.seek(_m(11));
      expect(rig.state.status, PlaybackStatus.error);
      expect(rig.state.error!.fileIndex, 1);
      expect(rig.state.error!.position, _m(11));
    });

    test(
      'when every file is bad, skipping walks to the last and stops',
      () async {
        final rig = await loadedAt(Duration.zero, missing: {0, 1, 2});
        expect(rig.state.error!.fileIndex, 0);
        await rig.engine.skipFile();
        expect(rig.state.error!.fileIndex, 1);
        expect(rig.state.position, _m(10));
        await rig.engine.skipFile();
        expect(rig.state.error!.fileIndex, 2);
        expect(rig.state.error!.actions, [PlaybackErrorAction.retry]);
        expect(rig.state.status, PlaybackStatus.error);
        expect(rig.state.position, _m(20));
      },
    );

    test('an error then a load of another book recovers and keeps the '
        'position of the failed one', () async {
      final rig = await loadedAt(_m(12), missing: {1});
      await rig.engine.load(_one);
      expect(rig.state.status, PlaybackStatus.ready);
      expect(rig.state.error, isNull);
      expect(await rig.storedMs(_three), _m(12).inMilliseconds);
      await rig.engine.play();
      expect(rig.state.status, PlaybackStatus.playing);
    });

    test('an error in a queued chapter jump, then a queued skip', () async {
      final rig = await loadedAt(_m(2));
      await rig.engine.play();
      rig.backend.missingLocations.add(loc(1));
      await Future.wait([
        rig.engine.seekToChapter(1),
        rig.engine.play(),
        rig.engine.skipFile(),
      ]);
      expect(
        rig.states.any(
          (s) => s.status == PlaybackStatus.error && s.error!.fileIndex == 1,
        ),
        isTrue,
      );
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, _m(20));
      expect(rig.backend.maxCallsInFlight, lessThanOrEqualTo(1));
    });

    test('a book that cannot be opened offers retry, with the saved '
        'position', () async {
      final rig = Rig()..source.markMissing(_three, {0});
      await rig.store.savePosition(_three, _m(3).inMilliseconds);
      await rig.engine.load(_three);
      await rig.engine.play();
      final e = rig.state.error!;
      expect(rig.state.status, PlaybackStatus.error);
      expect(e.kind, PlaybackErrorKind.missingFiles);
      expect(e.fileIndex, 0);
      expect(e.fileName, '1.mp3');
      expect(e.position, _m(3));
      expect(e.actions, [PlaybackErrorAction.retry]);
      expect(rig.state.book, isNull);
      expect(rig.backend.callsNamed('play'), isEmpty);
      expect(rig.backend.status.phase, BackendPhase.idle);
      await rig.engine.retry();
      expect(rig.state.error, e);
      expect(rig.backend.callsNamed('load'), isEmpty);
      rig.source.markMissing(_three, {});
      await rig.engine.retry();
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, _m(3));
      expect(rig.state.book!.title, 'Book three');
    });

    test('an unknown book offers no action', () async {
      final rig = Rig();
      await rig.engine.load('nope');
      expect(rig.state.error!.actions, isEmpty);
      await rig.engine.retry();
      expect(rig.state.error!.kind, PlaybackErrorKind.unknownBook);
    });

    test(
      'a file coming back is not noticed until the listener retries',
      () async {
        final rig = await loadedAt(_m(12), missing: {1});
        final calls = rig.backend.calls.length;
        rig.backend.missingLocations.clear();
        rig.source.setAvailable(_three, {0, 1, 2});
        await rig.advance(const Duration(hours: 3));
        expect(rig.state.status, PlaybackStatus.error);
        expect(rig.backend.calls, hasLength(calls));
      },
    );

    test('retry and skip outside an error do nothing', () async {
      final rig = Rig();
      await rig.engine.retry();
      await rig.engine.skipFile();
      expect(rig.state.status, PlaybackStatus.idle);
      await rig.loadAndPlay(_one);
      final calls = rig.backend.calls.length;
      await rig.engine.retry();
      await rig.engine.skipFile();
      expect(rig.backend.calls, hasLength(calls));
      expect(rig.state.status, PlaybackStatus.playing);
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
      expect(rig.state.error!.fileName, '1.mp3');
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

  group('chapters', () {
    Future<Rig> rigAt(String id, Duration at, {bool play = false}) async {
      final rig = Rig();
      await rig.engine.load(id);
      await rig.engine.seek(at);
      if (play) await rig.engine.play();
      await pumpEventQueue();
      return rig;
    }

    test('next goes to the start of the next chapter', () async {
      final rig = await rigAt(_chap, _m(5));
      await rig.engine.nextChapter();
      expect(rig.state.position, _m(10));
      expect(rig.state.chapterIndex, 2);
      expect(rig.backend.callsNamed('seek').last.args, [1, Duration.zero]);
      expect(rig.state.status, PlaybackStatus.ready);
      await pumpEventQueue();
      // Saved like a seek: written at once, flushed on pause or leaving.
      expect(rig.writes.last, (_chap, _m(10).inMilliseconds));
    });

    test('next in the last chapter does nothing', () async {
      final rig = await rigAt(_chap, _m(17), play: true);
      final seeks = rig.backend.callsNamed('seek').length;
      await rig.engine.nextChapter();
      expect(rig.backend.callsNamed('seek').length, seeks);
      expect(rig.state.position, _m(17));
      expect(rig.state.status, PlaybackStatus.playing);
    });

    test('previous restarts the chapter when past 3 seconds', () async {
      final rig = await rigAt(_chap, _m(4) + _s(20));
      await rig.engine.previousChapter();
      expect(rig.state.position, _m(4));
      expect(rig.state.chapterIndex, 1);
    });

    test('previous within 3 seconds goes to the previous chapter', () async {
      final rig = await rigAt(_chap, _m(4) + _s(2));
      await rig.engine.previousChapter();
      expect(rig.state.position, Duration.zero);
      expect(rig.state.chapterIndex, 0);
    });

    test('the threshold: below and at 3 s go back, above restarts', () async {
      for (final (offset, expected) in [
        (const Duration(milliseconds: 2999), 0),
        (const Duration(milliseconds: 3000), 0),
        (const Duration(milliseconds: 3001), 4),
        (Duration.zero, 0),
      ]) {
        final rig = await rigAt(_chap, _m(4) + offset);
        await rig.engine.previousChapter();
        expect(rig.state.position, _m(expected), reason: '$offset');
      }
    });

    test('the threshold counts audio position', () async {
      final rig = await rigAt(_chap, _m(4) + _s(1), play: true);
      await rig.advance(_s(2));
      expect(rig.state.positionInChapter, _s(3));
      await rig.engine.previousChapter();
      expect(rig.state.position, Duration.zero);
      expect(rig.state.status, PlaybackStatus.playing);
    });

    test('previous in the first chapter restarts it', () async {
      final rig = await rigAt(_chap, _s(10));
      await rig.engine.previousChapter();
      expect(rig.state.position, Duration.zero);
      await rig.engine.previousChapter();
      expect(rig.state.position, Duration.zero);
    });

    test('keeps playing while playing and paused while paused', () async {
      final rig = await rigAt(_chap, _m(5), play: true);
      await rig.engine.nextChapter();
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, _m(10));
      await rig.advance(_s(2));
      expect(rig.state.position, _m(10) + _s(2));
      await rig.engine.pause();
      await rig.engine.previousChapter();
      expect(rig.state.status, PlaybackStatus.paused);
      expect(rig.state.position, _m(4));
      await rig.advance(_s(5));
      expect(rig.state.position, _m(4));
      await rig.engine.seekToChapter(3);
      expect(rig.state.status, PlaybackStatus.paused);
      expect(rig.state.position, _m(15));
    });

    test('seekToChapter jumps across files and ignores bad indexes', () async {
      final rig = await rigAt(_chap, _m(1), play: true);
      await rig.engine.seekToChapter(3);
      expect(rig.backend.callsNamed('seek').last.args, [1, _m(5)]);
      expect(rig.state.fileIndex, 1);
      expect(rig.state.chapterTitle, 'Chapter 4');
      await rig.engine.seekToChapter(0);
      expect(rig.state.fileIndex, 0);
      expect(rig.state.position, Duration.zero);
      final seeks = rig.backend.callsNamed('seek').length;
      await rig.engine.seekToChapter(4);
      await rig.engine.seekToChapter(-1);
      expect(rig.backend.callsNamed('seek').length, seeks);
      expect(rig.state.position, Duration.zero);
    });

    test('a single-file book without chapters is one chapter', () async {
      final rig = await rigAt(_one, _m(10));
      expect(rig.state.chapterCount, 1);
      expect(rig.state.chapterTitle, 'Book one');
      final seeks = rig.backend.callsNamed('seek').length;
      await rig.engine.nextChapter();
      expect(rig.backend.callsNamed('seek').length, seeks);
      await rig.engine.previousChapter();
      expect(rig.state.position, Duration.zero);
    });

    test('fallback chapters are the files', () async {
      final rig = await rigAt(_three, _m(15));
      expect(rig.state.chapterCount, 3);
      await rig.engine.nextChapter();
      expect(rig.state.position, _m(20));
      expect(rig.state.fileIndex, 2);
      await rig.engine.previousChapter();
      expect(rig.state.position, _m(10));
      await rig.engine.seekToChapter(0);
      expect(rig.state.position, Duration.zero);
    });

    test('without a book the commands do nothing', () async {
      final rig = Rig();
      await rig.engine.nextChapter();
      await rig.engine.previousChapter();
      await rig.engine.seekToChapter(0);
      expect(rig.backend.calls, isEmpty);
      expect(rig.state.status, PlaybackStatus.idle);
    });

    test('rapid presses all count', () async {
      final rig = await rigAt(_chap, Duration.zero, play: true);
      final holds = Holds(rig.backend)..holdNext('seek');
      final presses = [
        rig.engine.nextChapter(),
        rig.engine.nextChapter(),
        rig.engine.nextChapter(),
      ];
      await pumpEventQueue();
      await holds.release('seek');
      await Future.wait(presses);
      expect(rig.state.position, _m(15));
      expect(rig.state.chapterIndex, 3);
      await Future.wait([
        rig.engine.previousChapter(),
        rig.engine.previousChapter(),
      ]);
      // From the start of chapter 4: back to 3, then back to 2.
      expect(rig.state.position, _m(4));
      expect(rig.backend.maxCallsInFlight, 1);
    });

    test('a seek then a chapter jump both run', () async {
      final rig = await rigAt(_chap, Duration.zero);
      await Future.wait([rig.engine.seek(_m(5)), rig.engine.nextChapter()]);
      expect(rig.state.position, _m(10));
    });

    test('a chapter jump superseded by a load is dropped', () async {
      final rig = await rigAt(_chap, _m(1));
      final holds = Holds(rig.backend)..holdNext('seek');
      final jump = rig.engine.nextChapter();
      await pumpEventQueue();
      final queued = rig.engine.nextChapter();
      final load = rig.engine.load(_one);
      await pumpEventQueue();
      await holds.release('seek');
      await Future.wait([jump, queued, load]);
      expect(rig.state.bookId, _one);
      expect(rig.state.position, Duration.zero);
      // The second jump never reached the backend.
      expect(rig.backend.callsNamed('seek').length, 2);
    });

    test(
      'a chapter jump issued after a load applies to the new book',
      () async {
        final rig = await rigAt(_chap, _m(1));
        final load = rig.engine.load(_three);
        final jump = rig.engine.nextChapter();
        await Future.wait([load, jump]);
        expect(rig.state.bookId, _three);
        expect(rig.state.position, _m(10));
      },
    );

    test('per-chapter progress follows playback across a boundary', () async {
      final rig = await rigAt(_chap, _m(4) - _s(2), play: true);
      var s = rig.state;
      expect(s.chapterIndex, 0);
      expect(s.chapterTitle, 'Chapter 1');
      expect(s.chapterStart, Duration.zero);
      expect(s.chapterDuration, _m(4));
      expect(s.positionInChapter, _m(4) - _s(2));
      expect(s.chapterCount, 4);
      await rig.advance(_s(2));
      s = rig.state;
      expect(s.chapterIndex, 1);
      expect(s.chapterTitle, 'Chapter 2');
      expect(s.chapterStart, _m(4));
      expect(s.chapterDuration, _m(6));
      expect(s.positionInChapter, Duration.zero);
      await rig.advance(_s(30));
      expect(rig.state.positionInChapter, _s(30));
      expect(rig.state, isNot(equals(s)));
    });

    test('per-chapter progress survives a duration correction', () async {
      final rig = await rigAt(_chap, _m(11), play: true);
      expect(rig.state.chapterIndex, 2);
      expect(rig.state.positionInChapter, _m(1));
      rig.backend.reportDuration(0, _m(12));
      await pumpEventQueue();
      final s = rig.state;
      expect(s.position, _m(13));
      expect(s.chapterIndex, 2);
      expect(s.chapterStart, _m(12));
      expect(s.positionInChapter, _m(1));
      expect(s.chapterDuration, _m(5));
      expect(s.chapterCount, 4);
    });

    test('fallback chapters follow a duration correction', () async {
      final rig = await rigAt(_three, _m(15), play: true);
      rig.backend.reportDuration(0, _m(12));
      await pumpEventQueue();
      final s = rig.state;
      expect(s.chapterIndex, 1);
      expect(s.chapterStart, _m(12));
      expect(s.chapterDuration, _m(10));
      expect(s.positionInChapter, _m(5));
      await rig.engine.previousChapter();
      expect(rig.state.position, _m(12));
    });

    test('the idle state has no chapter progress', () {
      const s = PlaybackState.initial;
      expect(s.chapterIndex, isNull);
      expect(s.chapterTitle, isNull);
      expect(s.chapterCount, 0);
      expect(s.chapterDuration, Duration.zero);
      expect(s.positionInChapter, Duration.zero);
    });
  });

  group('speed', () {
    test('set speed while playing reaches backend, state and store', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      await rig.advance(_s(10));
      final before = rig.state.position;
      await rig.engine.setSpeed(1.35);
      await pumpEventQueue();
      expect(rig.state.speed, 1.35);
      expect(rig.backend.speed, 1.35);
      expect(rig.state.position, before);
      expect(rig.state.status, PlaybackStatus.playing);
      expect((await rig.store.load(_one))!.speed, 1.35);
      await rig.advance(_s(10));
      expect(rig.state.position, before + const Duration(milliseconds: 13500));
    });

    test('set speed while paused keeps position and stays paused', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      await rig.advance(_s(10));
      await rig.engine.pause();
      await pumpEventQueue();
      final before = rig.state.position;
      await rig.engine.setSpeed(2.0);
      await pumpEventQueue();
      expect(rig.state.speed, 2.0);
      expect(rig.backend.speed, 2.0);
      expect(rig.state.position, before);
      expect(rig.state.status, PlaybackStatus.paused);
      expect((await rig.store.load(_one))!.speed, 2.0);
    });

    test('set speed while ready (before the first play)', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.setSpeed(0.75);
      expect(rig.state.status, PlaybackStatus.ready);
      expect(rig.state.speed, 0.75);
      expect(rig.backend.speed, 0.75);
    });

    test('snaps to 0.05 and clamps to 0.5..4.0', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      for (final (asked, expected) in [
        (5.0, 4.0),
        (0.1, 0.5),
        (-3.0, 0.5),
        (1.37, 1.35),
        (1.375, 1.4),
        (double.nan, 1.0),
        (double.infinity, 1.0),
        (1.05 + 0.05, 1.1),
      ]) {
        await rig.engine.setSpeed(asked);
        expect(rig.state.speed, expected, reason: '$asked');
        expect(rig.backend.speed, expected, reason: '$asked');
      }
    });

    test('without a book it does nothing', () async {
      final rig = Rig();
      await rig.engine.setSpeed(2.0);
      expect(rig.state.speed, 1.0);
      expect(rig.backend.callsNamed('setSpeed'), isEmpty);
    });

    test('a speed set while loading applies to the new book', () async {
      final rig = Rig();
      unawaited(rig.engine.load(_one));
      final set = rig.engine.setSpeed(1.5);
      await set;
      expect(rig.state.bookId, _one);
      expect(rig.state.speed, 1.5);
      expect(rig.backend.speed, 1.5);
    });

    test('is saved per book and restored on load', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.setSpeed(1.5);
      await rig.engine.load(_two);
      expect(rig.state.speed, 1.0);
      expect(rig.backend.speed, 1.0);
      await rig.engine.load(_one);
      expect(rig.state.speed, 1.5);
      expect(rig.backend.speed, 1.5);
      expect((await rig.store.load(_two))!.speed, isNull);
    });

    test('a per-book speed does not change the global default', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.setSpeed(1.5);
      expect(rig.engine.defaultSpeed, 1.0);
      expect(await rig.settings.defaultSpeed(), PlaybackSpeed.normal);
    });

    test('the global default applies to books without a speed', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.setDefaultSpeed(1.25);
      expect(rig.state.speed, 1.25);
      expect(rig.backend.speed, 1.25);
      expect(rig.engine.defaultSpeed, 1.25);
      expect(await rig.settings.defaultSpeed(), PlaybackSpeed.of(1.25));
      // The loaded book did not get its own speed.
      expect((await rig.store.load(_one))!.speed, isNull);
      await rig.engine.load(_two);
      expect(rig.state.speed, 1.25);
      await rig.engine.setDefaultSpeed(1.5);
      expect(rig.state.speed, 1.5);
    });

    test('the global default leaves a book with its own speed alone', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.setSpeed(1.5);
      await rig.engine.setDefaultSpeed(2.0);
      expect(rig.state.speed, 1.5);
      expect(rig.backend.speed, 1.5);
      await rig.engine.load(_two);
      expect(rig.state.speed, 2.0);
    });

    test('the default is clamped and works without a book', () async {
      final rig = Rig();
      await rig.engine.setDefaultSpeed(9.0);
      expect(rig.engine.defaultSpeed, 4.0);
      await rig.engine.load(_one);
      expect(rig.state.speed, 4.0);
      expect(rig.backend.speed, 4.0);
    });

    test('the default is read from the settings at the first load', () async {
      final settings = InMemoryPlaybackSettingsStore(PlaybackSpeed.of(1.75));
      final rig = Rig(settings: settings);
      await rig.engine.load(_one);
      expect(rig.state.speed, 1.75);
      expect(rig.engine.defaultSpeed, 1.75);
    });

    test('a failing settings store does not stop playback', () async {
      final rig = Rig(settings: _FailingSettings());
      await rig.engine.load(_one);
      expect(rig.state.speed, 1.0);
      await rig.engine.setDefaultSpeed(1.5);
      expect(rig.state.speed, 1.5);
      await rig.engine.play();
      expect(rig.state.status, PlaybackStatus.playing);
    });

    test('a failing store write keeps the speed for the session', () async {
      final rig = Rig();
      final failing = _FailingStore(rig.store)..failing = true;
      final engine = PlaybackEngine(
        backend: rig.backend,
        store: failing,
        source: rig.source,
        clock: rig.clock,
      );
      await engine.load(_one);
      await engine.setSpeed(1.5);
      await pumpEventQueue();
      expect(engine.state.speed, 1.5);
      expect(failing.failures, greaterThan(0));
      await engine.dispose();
    });

    test(
      'the save timer counts audio seconds and restarts on change',
      () async {
        final rig = Rig();
        await rig.loadAndPlay(_one);
        // 3 s of wall time at 1×, then 2×: the change saves at once (so the
        // restart cannot stretch the gap between saves) and the period
        // becomes 2.5 s wall.
        await rig.advance(_s(3));
        await rig.engine.setSpeed(2.0);
        await pumpEventQueue();
        expect(rig.writes, [(_one, 3000)]);
        await rig.advance(const Duration(milliseconds: 2400));
        expect(rig.writes, [(_one, 3000)]);
        await rig.advance(const Duration(milliseconds: 100));
        // 3 s at 1× + 2.5 s at 2× = 8 s of audio.
        expect(rig.writes, [(_one, 3000), (_one, 8000)]);
        await rig.advance(const Duration(milliseconds: 2500));
        expect(rig.writes.last, (_one, 13000));
        // Back to 1×: the period grows to 5 s wall again.
        await rig.engine.setSpeed(1.0);
        await pumpEventQueue();
        final count = rig.writes.length;
        await rig.advance(const Duration(milliseconds: 4900));
        expect(rig.writes, hasLength(count));
        await rig.advance(const Duration(milliseconds: 100));
        expect(rig.writes, hasLength(count + 1));
      },
    );

    test(
      'below 1× the save timer stays at the interval of wall time',
      () async {
        final rig = Rig();
        await rig.loadAndPlay(_one);
        await rig.engine.setSpeed(0.5);
        await pumpEventQueue();
        await rig.advance(const Duration(milliseconds: 4900));
        expect(rig.writes, isEmpty);
        await rig.advance(const Duration(milliseconds: 100));
        // 5 s wall at 0.5× is 2.5 s of audio: saved more often than needed.
        expect(rig.writes, [(_one, 2500)]);
      },
    );

    test('a speed change while paused starts no timer', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      await rig.engine.pause();
      await pumpEventQueue();
      final count = rig.writes.length;
      await rig.engine.setSpeed(2.0);
      await rig.advance(_m(1));
      expect(rig.writes, hasLength(count));
    });
  });

  group('remaining time', () {
    test('divides by the speed and follows speed changes', () async {
      final rig = Rig();
      await rig.engine.load(_chap);
      expect(rig.state.remainingInBook, _m(20));
      expect(rig.state.remainingInChapter, _m(4));
      await rig.engine.setSpeed(2.0);
      expect(rig.state.remainingInBook, _m(10));
      expect(rig.state.remainingInChapter, _m(2));
      await rig.engine.setSpeed(1.5);
      expect(rig.state.remainingInChapter, _s(160));
      expect(rig.state.remainingInBook, const Duration(seconds: 800));
      expect(rig.state.audioRemainingInBook, _m(20));
      expect(rig.state.audioRemainingInChapter, _m(4));
    });

    test('rounds as the timeline does at awkward speeds', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.setSpeed(1.35);
      final raw = _m(60).inMicroseconds;
      expect(
        rig.state.remainingInBook,
        Duration(microseconds: (raw / 1.35).round()),
      );
    });

    test('follows seeks, chapter jumps and playback', () async {
      final rig = Rig();
      await rig.engine.load(_chap);
      await rig.engine.setSpeed(2.0);
      await rig.engine.seek(_m(10));
      expect(rig.state.remainingInBook, _m(5));
      await rig.engine.nextChapter();
      final chapter = rig.state.chapter!;
      expect(rig.state.remainingInChapter, (chapter.end - chapter.start) ~/ 2);
      expect(rig.state.remainingInBook, (_m(20) - chapter.start) ~/ 2);
      await rig.engine.play();
      await rig.advance(_s(30));
      // 30 s of wall time at 2× is 60 s of audio.
      expect(rig.state.remainingInBook, (_m(20) - chapter.start - _m(1)) ~/ 2);
    });

    test('follows duration corrections', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.setSpeed(2.0);
      expect(rig.state.remainingInBook, _m(30));
      rig.backend.reportDuration(0, _m(40));
      await pumpEventQueue();
      expect(rig.state.remainingInBook, _m(20));
      expect(rig.state.audioRemainingInBook, _m(40));
    });

    test('is zero without a book and at the end', () async {
      final rig = Rig();
      expect(rig.state.remainingInBook, Duration.zero);
      expect(rig.state.remainingInChapter, Duration.zero);
      await rig.engine.load(_one);
      await rig.engine.seek(_m(60));
      expect(rig.state.remainingInBook, Duration.zero);
      expect(rig.state.remainingInChapter, Duration.zero);
    });
  });

  group('volume boost', () {
    List<double> volumes(Rig rig) => [
      for (final c in rig.backend.callsNamed('setVolume'))
        c.args.first as double,
    ];

    test('is off by default and never touches the backend volume', () async {
      final rig = Rig();
      expect(rig.engine.volumeBoostAvailable, isTrue);
      expect(rig.engine.volumeBoost, isFalse);
      await rig.loadAndPlay(_one);
      expect(rig.backend.callsNamed('setVolume'), isEmpty);
      expect(rig.backend.volume, 1.0);
    });

    test(
      'on raises the volume above 1.0, keeping position and speed',
      () async {
        final rig = Rig();
        await rig.loadAndPlay(_one);
        await rig.engine.setSpeed(1.5);
        await rig.advance(_s(10));
        final position = rig.state.position;
        await rig.engine.setVolumeBoost(on: true);
        expect(rig.engine.volumeBoost, isTrue);
        expect(rig.backend.volume, PlaybackEngine.volumeBoostGain);
        expect(rig.backend.volume, greaterThan(1.0));
        expect(rig.state.position, position);
        expect(rig.state.speed, 1.5);
        expect(rig.backend.speed, 1.5);
        expect(rig.state.status, PlaybackStatus.playing);
        await rig.engine.setVolumeBoost(on: false);
        expect(rig.backend.volume, 1.0);
        expect(rig.engine.volumeBoost, isFalse);
        expect(rig.state.position, position);
      },
    );

    test('is capped at the backend maximum', () async {
      final rig = Rig(maxVolume: 1.5);
      await rig.engine.setVolumeBoost(on: true);
      expect(rig.backend.volume, 1.5);
    });

    test('applies to later books, and before the first load of one', () async {
      final rig = Rig();
      await rig.engine.setVolumeBoost(on: true);
      await rig.loadAndPlay(_one);
      await rig.loadAndPlay(_three);
      expect(rig.backend.volume, PlaybackEngine.volumeBoostGain);
      expect(volumes(rig), [PlaybackEngine.volumeBoostGain]);
      expect(await rig.settings.volumeBoost(), isTrue);
    });

    test('is withheld where the platform has none', () async {
      final settings = InMemoryPlaybackSettingsStore();
      await settings.setVolumeBoost(on: true);
      final rig = Rig(
        capabilities: PlaybackCapabilities.ios,
        maxVolume: 1.0,
        settings: settings,
      );
      expect(rig.engine.volumeBoostAvailable, isFalse);
      await rig.loadAndPlay(_one);
      expect(rig.engine.volumeBoost, isFalse);
      await rig.engine.setVolumeBoost(on: true);
      expect(rig.engine.volumeBoost, isFalse);
      expect(rig.backend.callsNamed('setVolume'), isEmpty);
      expect(rig.backend.volume, 1.0);
      // Setting it did not write anything either.
      await settings.setVolumeBoost(on: false);
      await rig.engine.setVolumeBoost(on: true);
      expect(await settings.volumeBoost(), isFalse);
    });

    test('persists across a restart and is applied before the load', () async {
      final first = Rig();
      await first.engine.setVolumeBoost(on: true);
      await first.engine.dispose();
      final second = Rig(
        settings: first.settings,
        clock: first.clock,
        store: first.store,
      );
      expect(second.engine.volumeBoost, isFalse, reason: 'not read yet');
      await second.loadAndPlay(_one);
      expect(second.engine.volumeBoost, isTrue);
      expect(second.backend.volume, PlaybackEngine.volumeBoostGain);
      final names = [for (final c in second.backend.calls) c.name];
      expect(names.indexOf('setVolume'), lessThan(names.indexOf('load')));
    });

    test('a failing settings store keeps boost off without failing', () async {
      final rig = Rig(settings: _FailingSettings());
      await rig.loadAndPlay(_one);
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.engine.volumeBoost, isFalse);
      await rig.engine.setVolumeBoost(on: true);
      expect(rig.engine.volumeBoost, isTrue);
      expect(rig.backend.volume, PlaybackEngine.volumeBoostGain);
    });
  });

  group('smart rewind', () {
    /// Plays [id] to [at], pauses and lets [pause] of wall time pass.
    Future<void> pausedAt(
      Rig rig,
      String id,
      Duration at,
      Duration pause,
    ) async {
      await rig.engine.load(id);
      await rig.engine.seek(at);
      await rig.engine.play();
      await rig.engine.pause();
      await pumpEventQueue();
      expect(rig.state.position, at);
      await rig.advance(pause);
    }

    Rig restarted(Rig rig) =>
        Rig(settings: rig.settings, clock: rig.clock, store: rig.store);

    test('pause records the time with the store', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      await rig.advance(_s(30));
      await rig.engine.pause();
      await pumpEventQueue();
      final pausedAtTime = rig.clock.now();
      expect((await rig.store.load(_one))!.lastPauseAt, pausedAtTime);
      // A pause while paused changes nothing.
      await rig.advance(_m(1));
      await rig.engine.pause();
      await pumpEventQueue();
      expect((await rig.store.load(_one))!.lastPauseAt, pausedAtTime);
    });

    test('rewinds by the table at every boundary of the pause', () async {
      final cases = <(Duration, Duration)>[
        (_s(9), Duration.zero),
        (_s(10), _s(5)),
        (_s(59), _s(5)),
        (_s(60), _s(10)),
        (_s(599), _s(10)),
        (_m(10), _s(15)),
        (_s(3599), _s(15)),
        (_m(60), _s(30)),
        (const Duration(hours: 5), _s(30)),
      ];
      for (final (pause, rewind) in cases) {
        final rig = Rig();
        await pausedAt(rig, _one, _m(10), pause);
        await rig.engine.play();
        expect(rig.state.position, _m(10) - rewind, reason: '$pause');
        expect(rig.state.status, PlaybackStatus.playing);
      }
    });

    test('seeks first and then plays, so no audio precedes the jump', () async {
      final rig = Rig();
      await pausedAt(rig, _one, _m(10), const Duration(hours: 2));
      final before = rig.backend.calls.length;
      await rig.engine.play();
      final tail = [for (final c in rig.backend.calls.skip(before)) c.name];
      expect(tail, ['seek', 'play']);
      expect(rig.backend.calls[before].args, [0, _m(10) - _s(30)]);
      expect(rig.state.position, _m(10) - _s(30));
    });

    test('a short pause makes no seek', () async {
      final rig = Rig();
      await pausedAt(rig, _one, _m(10), _s(5));
      final seeks = rig.backend.callsNamed('seek').length;
      await rig.engine.play();
      expect(rig.backend.callsNamed('seek'), hasLength(seeks));
      expect(rig.state.position, _m(10));
    });

    test('never rewinds before the start of the book', () async {
      final rig = Rig();
      await pausedAt(rig, _one, _s(10), const Duration(hours: 2));
      await rig.engine.play();
      expect(rig.state.position, Duration.zero);
      await rig.advance(_s(1));
      expect(rig.state.position, _s(1));
    });

    test('at position zero there is nothing to rewind', () async {
      final rig = Rig();
      await pausedAt(rig, _one, Duration.zero, const Duration(hours: 2));
      final seeks = rig.backend.callsNamed('seek').length;
      await rig.engine.play();
      expect(rig.backend.callsNamed('seek'), hasLength(seeks));
      expect(rig.state.position, Duration.zero);
    });

    test('crosses file and chapter boundaries', () async {
      final rig = Rig();
      await pausedAt(rig, _three, _m(10) + _s(10), const Duration(hours: 1));
      expect(rig.state.fileIndex, 1);
      await rig.engine.play();
      expect(rig.state.position, _m(10) - _s(20));
      expect(rig.state.fileIndex, 0);
      expect(rig.state.chapter!.index, 0);
    });

    test('applies once: the next resume needs a new pause', () async {
      final rig = Rig();
      await pausedAt(rig, _one, _m(10), const Duration(hours: 2));
      await rig.engine.play();
      await rig.engine.play();
      expect(rig.state.position, _m(10) - _s(30));
      await rig.advance(_s(20));
      await rig.engine.pause();
      await rig.advance(_s(5));
      await rig.engine.play();
      // 5 seconds is a short pause.
      expect(rig.state.position, _m(10) - _s(10));
    });

    test('a second long pause rewinds again from where it stopped', () async {
      final rig = Rig();
      await pausedAt(rig, _one, _m(20), const Duration(hours: 2));
      await rig.engine.play();
      await rig.engine.pause();
      await rig.advance(_m(11));
      await rig.engine.play();
      expect(rig.state.position, _m(20) - _s(30) - _s(15));
    });

    test('survives a restart: the pause time comes from the store', () async {
      final first = Rig();
      await pausedAt(first, _one, _m(10), const Duration(hours: 2));
      await first.engine.dispose();
      final second = restarted(first);
      await second.engine.load(_one);
      expect(second.state.position, _m(10));
      await second.engine.play();
      expect(second.state.position, _m(10) - _s(30));
      // Another restart after a short wait counts from the latest pause.
      await second.engine.pause();
      await second.engine.dispose();
      final third = restarted(first);
      await third.advance(_s(20));
      await third.loadAndPlay(_one);
      expect(third.state.position, _m(10) - _s(30) - _s(5));
    });

    test('a book that was never paused resumes without a rewind', () async {
      final rig = Rig();
      await rig.store.savePosition(_one, _m(10).inMilliseconds);
      await rig.advance(const Duration(days: 2));
      await rig.loadAndPlay(_one);
      expect(rig.state.position, _m(10));
    });

    test('leaving a playing book for another counts as its pause', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      await rig.advance(_m(10));
      await rig.engine.load(_three);
      expect((await rig.store.load(_one))!.lastPauseAt, rig.clock.now());
      await rig.advance(const Duration(hours: 3));
      await rig.loadAndPlay(_one);
      expect(rig.state.position, _m(10) - _s(30));
    });

    test('disabled: no rewind however long the pause', () async {
      final rig = Rig();
      await rig.engine.setSmartRewind(
        SmartRewindPolicy.standard().withEnabled(false),
      );
      await pausedAt(rig, _one, _m(10), const Duration(hours: 2));
      await rig.engine.play();
      expect(rig.state.position, _m(10));
      expect(
        await rig.settings.smartRewind(),
        SmartRewindPolicy.standard().withEnabled(false),
      );
    });

    test('a policy read from settings at load is used', () async {
      final settings = InMemoryPlaybackSettingsStore();
      await settings.setSmartRewind(
        SmartRewindPolicy(
          steps: [SmartRewindStep(under: _s(30), rewind: _s(2))],
          beyond: _s(45),
        ),
      );
      final rig = Rig(settings: settings);
      await pausedAt(rig, _one, _m(10), _m(5));
      expect(rig.engine.smartRewind.beyond, _s(45));
      await rig.engine.play();
      expect(rig.state.position, _m(10) - _s(45));
    });

    test('a custom table set while paused applies at resume', () async {
      final rig = Rig();
      await pausedAt(rig, _one, _m(10), _s(20));
      await rig.engine.setSmartRewind(
        SmartRewindPolicy(
          steps: [SmartRewindStep(under: _s(30), rewind: _s(2))],
          beyond: _s(45),
        ),
      );
      await rig.engine.play();
      expect(rig.state.position, _m(10) - _s(2));
    });

    test('a seek while paused cancels the pending rewind', () async {
      final rig = Rig();
      await pausedAt(rig, _one, _m(10), const Duration(hours: 2));
      await rig.engine.seek(_m(30));
      await rig.engine.play();
      expect(rig.state.position, _m(30));
      expect(rig.backend.callsNamed('seek').last.args, [0, _m(30)]);
    });

    test('a queued seek then play does not rewind either', () async {
      final rig = Rig();
      await pausedAt(rig, _one, _m(10), const Duration(hours: 2));
      unawaited(rig.engine.seek(_m(30)));
      await rig.engine.play();
      expect(rig.state.position, _m(30));
    });

    test('a chapter jump while paused cancels the pending rewind', () async {
      final rig = Rig();
      await pausedAt(rig, _chap, _m(5), const Duration(hours: 2));
      await rig.engine.nextChapter();
      expect(rig.state.position, _m(10));
      await rig.engine.play();
      expect(rig.state.position, _m(10));
    });

    test('a seek while playing leaves the next pause to rewind', () async {
      final rig = Rig();
      await rig.loadAndPlay(_one);
      await rig.engine.seek(_m(20));
      await rig.engine.pause();
      await rig.advance(const Duration(hours: 2));
      await rig.engine.play();
      expect(rig.state.position, _m(20) - _s(30));
    });

    test('a seek, then a pause and a wait, rewinds from the seek', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.seek(_m(20));
      await rig.engine.play();
      await rig.engine.pause();
      await rig.advance(_m(11));
      await rig.engine.play();
      expect(rig.state.position, _m(20) - _s(15));
    });

    test('a failing settings store keeps the standard table', () async {
      final rig = Rig(settings: _FailingSettings());
      await pausedAt(rig, _one, _m(10), const Duration(hours: 2));
      await rig.engine.play();
      expect(rig.state.position, _m(10) - _s(30));
    });
  });

  group('skip', () {
    test('default to 15 s back and 30 s forward', () async {
      final rig = Rig();
      expect(rig.engine.skipBackInterval, _s(15));
      expect(rig.engine.skipForwardInterval, _s(30));
      await rig.engine.load(_one);
      await rig.engine.seek(_m(10));
      await rig.engine.skipBack();
      expect(rig.state.position, _m(10) - _s(15));
      await rig.engine.skipForward();
      expect(rig.state.position, _m(10) - _s(15) + _s(30));
    });

    test('clamp at both ends of the book', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.seek(_s(5));
      await rig.engine.skipBack();
      expect(rig.state.position, Duration.zero);
      await rig.engine.skipBack();
      expect(rig.state.position, Duration.zero);
      await rig.engine.seek(_m(60) - _s(10));
      await rig.engine.skipForward();
      expect(rig.state.position, _m(60));
    });

    test('cross file boundaries in both directions', () async {
      final rig = Rig();
      await rig.engine.load(_three);
      await rig.engine.seek(_m(10) + _s(5));
      expect(rig.state.fileIndex, 1);
      await rig.engine.skipBack();
      expect(rig.state.position, _m(10) - _s(10));
      expect(rig.state.fileIndex, 0);
      expect(rig.backend.callsNamed('seek').last.args, [0, _m(10) - _s(10)]);
      await rig.engine.skipForward();
      expect(rig.state.position, _m(10) + _s(20));
      expect(rig.state.fileIndex, 1);
    });

    test('cross chapter boundaries', () async {
      final rig = Rig();
      await rig.engine.load(_chap);
      final start = rig.state.timeline!.chapters[1].start;
      await rig.engine.seek(start - _s(10));
      final before = rig.state.chapterIndex;
      await rig.engine.skipForward();
      expect(rig.state.position, start + _s(20));
      expect(rig.state.chapterIndex, before! + 1);
    });

    test('rapid presses all count', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.seek(_m(10));
      final presses = [for (var i = 0; i < 5; i++) rig.engine.skipForward()];
      await Future.wait(presses);
      expect(rig.state.position, _m(10) + _s(150));
      final back = [for (var i = 0; i < 4; i++) rig.engine.skipBack()];
      await Future.wait(back);
      expect(rig.state.position, _m(10) + _s(90));
    });

    test('a press behind a seek moves from the seek target', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      final done = [rig.engine.seek(_m(20)), rig.engine.skipForward()];
      await Future.wait(done);
      expect(rig.state.position, _m(20) + _s(30));
    });

    test(
      'while playing: keeps playing and continues from the target',
      () async {
        final rig = Rig();
        await rig.engine.load(_one);
        await rig.engine.seek(_m(10));
        await rig.engine.play();
        await rig.engine.skipForward();
        expect(rig.state.status, PlaybackStatus.playing);
        expect(rig.backend.status.playing, isTrue);
        expect(rig.state.position, _m(10) + _s(30));
        await rig.advance(_s(4));
        expect(rig.state.position, _m(10) + _s(34));
      },
    );

    test('while paused: stays paused', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.seek(_m(10));
      await rig.engine.skipBack();
      expect(rig.state.status, PlaybackStatus.ready);
      await rig.engine.play();
      await rig.engine.pause();
      await rig.engine.skipBack();
      expect(rig.state.status, PlaybackStatus.paused);
      expect(rig.backend.status.playing, isFalse);
    });

    test('is saved like a seek', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.seek(_m(10));
      await rig.engine.skipForward();
      await pumpEventQueue();
      expect(await rig.storedMs(_one), (_m(10) + _s(30)).inMilliseconds);
    });

    test('while paused it cancels a pending smart rewind', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.seek(_m(20));
      await rig.engine.play();
      await rig.engine.pause();
      await rig.advance(const Duration(hours: 2));
      await rig.engine.skipForward();
      await rig.engine.play();
      expect(rig.state.position, _m(20) + _s(30));
    });

    test('while playing it leaves the next pause to rewind', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.seek(_m(20));
      await rig.engine.play();
      await rig.engine.skipForward();
      await rig.engine.pause();
      await rig.advance(const Duration(hours: 2));
      await rig.engine.play();
      expect(rig.state.position, _m(20) + _s(30) - _s(30));
    });

    test('without a book it does nothing', () async {
      final rig = Rig();
      await rig.engine.skipBack();
      await rig.engine.skipForward();
      expect(rig.state.status, PlaybackStatus.idle);
      expect(rig.backend.callsNamed('seek'), isEmpty);
    });

    test('settings changes are announced once per changed value', () async {
      final rig = Rig();
      var heard = 0;
      final sub = rig.engine.settingsChanges.listen((_) => heard++);
      addTearDown(sub.cancel);
      await rig.engine.setSkipForwardInterval(_s(45));
      await rig.engine.setSkipForwardInterval(_s(45));
      await rig.engine.setSkipBackInterval(_s(20));
      await rig.engine.setSmartRewind(
        SmartRewindPolicy.standard().withEnabled(false),
      );
      await pumpEventQueue();
      expect(heard, 3);
    });

    test('a changed interval applies to the next press and persists', () async {
      final rig = Rig();
      await rig.engine.load(_one);
      await rig.engine.seek(_m(10));
      await rig.engine.setSkipForwardInterval(_s(45));
      await rig.engine.setSkipBackInterval(_s(20));
      await rig.engine.skipForward();
      expect(rig.state.position, _m(10) + _s(45));
      await rig.engine.skipBack();
      expect(rig.state.position, _m(10) + _s(25));
      expect(await rig.settings.skipForward(), _s(45));
      expect(await rig.settings.skipBack(), _s(20));

      final again = Rig(
        settings: rig.settings,
        clock: rig.clock,
        store: rig.store,
      );
      await again.engine.load(_one);
      expect(again.engine.skipForwardInterval, _s(45));
      expect(again.engine.skipBackInterval, _s(20));
      final at = again.state.position;
      await again.engine.skipForward();
      expect(again.state.position, at + _s(45));
    });

    test(
      'a press queued behind a change keeps the interval it was made with',
      () async {
        final rig = Rig();
        await rig.engine.load(_one);
        await rig.engine.seek(_m(10));
        final press = rig.engine.skipForward();
        final change = rig.engine.setSkipForwardInterval(_s(60));
        await Future.wait([press, change]);
        expect(rig.state.position, _m(10) + _s(30));
      },
    );

    test('a press right behind load uses the stored interval', () async {
      final rig = Rig();
      await rig.settings.setSkipForward(_s(60));
      final done = [rig.engine.load(_one), rig.engine.skipForward()];
      await Future.wait(done);
      expect(rig.state.position, _s(60));
    });

    test('rejects an interval that is not offered', () async {
      final rig = Rig();
      expect(() => rig.engine.setSkipBackInterval(_s(7)), throwsArgumentError);
      expect(
        () => rig.engine.setSkipForwardInterval(Duration.zero),
        throwsArgumentError,
      );
      expect(
        () => rig.engine.setSkipForwardInterval(
          const Duration(milliseconds: 15500),
        ),
        throwsArgumentError,
      );
      expect(rig.engine.skipBackInterval, _s(15));
      for (final seconds in allowedSkipSeconds) {
        await rig.engine.setSkipBackInterval(_s(seconds));
        expect(rig.engine.skipBackInterval, _s(seconds));
      }
    });

    test('a failing settings store keeps the defaults', () async {
      final rig = Rig(settings: _FailingSettings());
      await rig.engine.load(_one);
      await rig.engine.seek(_m(10));
      await rig.engine.skipForward();
      expect(rig.state.position, _m(10) + _s(30));
      await rig.engine.setSkipBackInterval(_s(60));
      await rig.engine.skipBack();
      expect(rig.state.position, _m(10) + _s(30) - _s(60));
    });
  });

  test('random command sequences keep the invariants', () async {
    final random = Random(20261209);
    final clock = FakeClock();
    // Positions are durable only once flushed, like the library store.
    final store = FakePlaybackStore(clock, {
      _chap: _m(20).inMilliseconds,
      _one: _m(60).inMilliseconds,
      _three: _m(30).inMilliseconds,
      _two: _m(120).inMilliseconds,
    }, deferPositions: true);
    final rig = Rig(clock: clock, store: store);
    final holds = Holds(rig.backend);
    const books = [_one, _three, _two, _chap];
    final totals = {_chap: _m(20), _one: _m(60), _three: _m(30), _two: _m(120)};
    final pending = <Future<void>>[];
    var last = '';
    final commands = <String>{};
    Duration? lastSeek;
    var lastPosition = Duration.zero;
    String? lastBook;
    var allowedDrop = Duration.zero;
    var durableChecks = 0;
    var lifecycleSaves = 0;
    var errorsSeen = 0;
    var recoveries = 0;
    var wasError = false;

    void check({required bool moved}) {
      final s = rig.state;
      expect(rig.backend.maxCallsInFlight, lessThanOrEqualTo(1));
      expect(s.position, greaterThanOrEqualTo(Duration.zero));
      expect(s.position, lessThanOrEqualTo(s.total));
      expect(s.speed, inInclusiveRange(0.5, 4.0));
      expect(PlaybackSpeed.of(s.speed).value, s.speed, reason: '${s.speed}');
      if (s.timeline != null) {
        expect(
          s.remainingInBook,
          s.timeline!.remainingInBook(s.position, speed: s.speed),
        );
        expect(s.remainingInChapter, lessThanOrEqualTo(s.remainingInBook));
      }
      if (!moved && s.bookId == lastBook && s.bookId != null) {
        // Only a smart rewind (at most 30 s) may step back on a resume.
        expect(
          s.position,
          greaterThanOrEqualTo(lastPosition - allowedDrop),
          reason: '$s',
        );
      }
      expect(rig.backend.volume, inInclusiveRange(1.0, 3.0));
      // An error is typed, names no directory and offers skip only where a
      // later file exists.
      if (s.status == PlaybackStatus.error) {
        errorsSeen++;
        final e = s.error!;
        expect(e.bookId, s.bookId, reason: '$s');
        expect(e.fileName ?? '', isNot(contains('/')), reason: '$s');
        if (e.canSkip) {
          expect(e.fileIndex, isNotNull, reason: '$s');
          expect(e.fileIndex! + 1, lessThan(s.timeline!.fileCount));
        }
        wasError = true;
      } else {
        expect(s.error, isNull, reason: '$s');
        if (wasError) recoveries++;
        wasError = false;
      }
      lastPosition = s.position;
      lastBook = s.bookId;
      for (final (id, ms) in rig.writes) {
        expect(ms, lessThanOrEqualTo(totals[id]!.inMilliseconds));
      }
      // Durability: with nothing held, what survives a kill now is never
      // ahead of the reported position and never more than the cadence
      // (5 s of audio) behind it.
      final id = s.bookId;
      if (id != null &&
          holds.pending.isEmpty &&
          s.status != PlaybackStatus.error &&
          s.status != PlaybackStatus.loading) {
        final durable = Duration(milliseconds: store.durablePositions[id] ?? 0);
        expect(durable, lessThanOrEqualTo(s.position), reason: '$s');
        expect(
          s.position - durable,
          lessThanOrEqualTo(_s(5)),
          reason: '$s durable $durable',
        );
        if (s.isPlaying) durableChecks++;
      }
    }

    Future<void> issue(int kind) async {
      switch (kind) {
        case 0:
          last = 'load:${books[random.nextInt(4)]}';
          pending.add(rig.engine.load(last.substring(5)));
        case 1:
          last = 'play';
          pending.add(rig.engine.play());
        case 2:
          last = 'pause';
          pending.add(rig.engine.pause());
        case 4:
          last = 'next';
          pending.add(rig.engine.nextChapter());
        case 5:
          last = 'previous';
          pending.add(rig.engine.previousChapter());
        case 6:
          last = 'chapter';
          pending.add(rig.engine.seekToChapter(random.nextInt(6) - 1));
        case 8:
          last = 'speed';
          pending.add(rig.engine.setSpeed(random.nextDouble() * 5));
        case 9:
          last = 'default';
          pending.add(rig.engine.setDefaultSpeed(random.nextDouble() * 5));
        case 10:
          last = 'boost';
          pending.add(rig.engine.setVolumeBoost(on: random.nextBool()));
        case 12:
          last = 'lifecycle';
          final save = random.nextBool()
              ? rig.engine.onAppPaused()
              : rig.engine.onAppDetached();
          pending.add(save.then((_) => lifecycleSaves++));
        case 13:
          last = 'retry';
          pending.add(rig.engine.retry());
        case 14:
          last = 'skip';
          pending.add(rig.engine.skipFile());
        case 15:
          // A file goes missing or comes back, in any book.
          last = 'toggle';
          final id = books[random.nextInt(4)];
          final file = '/books/$id/${random.nextInt(2) + 1}.mp3';
          if (random.nextInt(3) == 0) {
            rig.backend.missingLocations.add(file);
          } else {
            rig.backend.missingLocations.remove(file);
          }
        case 16:
          // The backend fails on the file it is on (when settled).
          last = 'fail';
          if (rig.backend.sources.isNotEmpty && holds.pending.isEmpty) {
            rig.backend.injectError(
              BackendError(
                BackendErrorKind.values[random.nextInt(4)],
                fileIndex: random.nextInt(rig.backend.sources.length),
              ),
            );
          }
        case 11:
          last = 'rewind';
          pending.add(
            rig.engine.setSmartRewind(
              SmartRewindPolicy.standard().withEnabled(random.nextBool()),
            ),
          );
        case 17:
          last = 'skipBack';
          pending.add(rig.engine.skipBack());
        case 18:
          last = 'skipForward';
          pending.add(rig.engine.skipForward());
        case 19:
          last = 'interval';
          final seconds =
              allowedSkipSeconds[random.nextInt(allowedSkipSeconds.length)];
          pending.add(
            random.nextBool()
                ? rig.engine.setSkipBackInterval(_s(seconds))
                : rig.engine.setSkipForwardInterval(_s(seconds)),
          );
        default:
          last = 'seek';
          lastSeek = Duration(seconds: random.nextInt(8000) - 600);
          pending.add(rig.engine.seek(lastSeek!));
      }
      commands.add(last.split(':').first);
    }

    for (var step = 0; step < 3000; step++) {
      final roll = random.nextInt(10);
      var moved = false;
      if (roll < 4) {
        if (random.nextBool()) {
          holds.holdNext(
            const ['load', 'play', 'pause', 'seek'][random.nextInt(4)],
          );
        }
        final kind = random.nextInt(20);
        moved =
            kind == 0 ||
            (kind >= 3 && kind < 8) ||
            kind == 14 ||
            kind == 17 ||
            kind == 18;
        if (kind == 1) allowedDrop = const Duration(seconds: 30);
        await issue(kind);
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
      allowedDrop = Duration.zero;
    }

    // A final command, then let everything land without time passing.
    rig.backend.missingLocations.clear();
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
    expect(
      commands,
      containsAll([
        'next',
        'previous',
        'chapter',
        'speed',
        'default',
        'boost',
        'rewind',
        'lifecycle',
        'retry',
        'skip',
        'toggle',
        'fail',
        'skipBack',
        'skipForward',
        'interval',
      ]),
    );
    expect(errorsSeen, greaterThan(10));
    expect(recoveries, greaterThan(0));
    expect(lifecycleSaves, greaterThan(10));
    expect(durableChecks, greaterThan(50));
    // The backend volume follows the boost switch once everything landed.
    expect(
      rig.backend.volume,
      rig.engine.volumeBoost ? PlaybackEngine.volumeBoostGain : 1.0,
    );
    // The backend always runs at the state's speed once settled.
    if (s.status != PlaybackStatus.idle && s.status != PlaybackStatus.error) {
      expect(rig.backend.speed, s.speed);
    }
    switch (last.split(':').first) {
      case 'load':
        expect(s.bookId, last.substring(5));
        expect(s.status, PlaybackStatus.ready);
      case 'play':
        if (s.bookId != null) {
          expect(
            s.status,
            isIn([
              PlaybackStatus.playing,
              PlaybackStatus.completed,
              PlaybackStatus.error,
            ]),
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

/// A settings store whose every call throws.
final class _FailingSettings implements PlaybackSettingsStore {
  @override
  Future<bool> sleepTimerNotifications() => Future.error(StateError('gone'));

  @override
  Future<void> setSleepTimerNotifications({required bool on}) =>
      Future.error(StateError('gone'));

  @override
  Future<PlaybackSpeed> defaultSpeed() => Future.error(StateError('gone'));

  @override
  Future<void> setDefaultSpeed(PlaybackSpeed speed) =>
      Future.error(StateError('gone'));

  @override
  Future<bool> volumeBoost() => Future.error(StateError('gone'));

  @override
  Future<void> setVolumeBoost({required bool on}) =>
      Future.error(StateError('gone'));

  @override
  Future<SmartRewindPolicy> smartRewind() => Future.error(StateError('gone'));

  @override
  Future<void> setSmartRewind(SmartRewindPolicy policy) =>
      Future.error(StateError('gone'));

  @override
  Future<bool> autoBookmarkOnPlay() => Future.error(StateError('gone'));

  @override
  Future<void> setAutoBookmarkOnPlay({required bool on}) =>
      Future.error(StateError('gone'));

  @override
  Future<bool> autoBookmarkOnSkip() => Future.error(StateError('gone'));

  @override
  Future<void> setAutoBookmarkOnSkip({required bool on}) =>
      Future.error(StateError('gone'));

  @override
  Future<bool> sleepFadeOut() => Future.error(StateError('gone'));

  @override
  Future<bool> shakeToExtend() => Future.error(StateError('gone'));

  @override
  Future<void> setShakeToExtend({required bool on}) =>
      Future.error(StateError('gone'));

  @override
  Future<SleepTimerWindow> sleepAutoWindow() =>
      Future.error(StateError('gone'));

  @override
  Future<void> setSleepAutoWindow(SleepTimerWindow window) =>
      Future.error(StateError('gone'));

  @override
  Future<void> setSleepFadeOut({required bool on}) =>
      Future.error(StateError('gone'));

  @override
  Future<Duration> skipBack() => Future.error(StateError('gone'));

  @override
  Future<void> setSkipBack(Duration interval) =>
      Future.error(StateError('gone'));

  @override
  Future<Duration> skipForward() => Future.error(StateError('gone'));

  @override
  Future<void> setSkipForward(Duration interval) =>
      Future.error(StateError('gone'));

  @override
  Future<bool> mixWithOthers() => Future.error(StateError('gone'));

  @override
  Future<void> setMixWithOthers({required bool on}) =>
      Future.error(StateError('gone'));

  @override
  Future<bool> autoPlayNext() => Future.error(StateError('gone'));

  @override
  Future<void> setAutoPlayNext({required bool on}) =>
      Future.error(StateError('gone'));

  @override
  Future<bool> notificationPermissionAsked() =>
      Future.error(StateError('gone'));

  @override
  Future<void> setNotificationPermissionAsked() =>
      Future.error(StateError('gone'));

  @override
  Future<bool> nearbyDevicesAnswered() => Future.error(StateError('gone'));

  @override
  Future<void> setNearbyDevicesAnswered() => Future.error(StateError('gone'));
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
  Future<void> savePosition(
    String bookId,
    int positionMs, {
    List<PlayedSpan> played = const [],
  }) => _write(() => _inner.savePosition(bookId, positionMs, played: played));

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
