@Tags(['playback-engine'])
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

Duration _s(int s) => Duration(seconds: s);
Duration _m(int m) => Duration(minutes: m);

const _a = 'a'; // two files of 30:00, saved at 10:00
const _b = 'b'; // one file of 1:00:00, saved at 0:00

PlayableBook _book(String id, int files, Duration each) => PlayableBook(
  id: id,
  title: 'Book $id',
  files: [
    for (var i = 0; i < files; i++)
      PlayableFile(
        index: i,
        location: '/books/$id/${i + 1}.mp3',
        duration: each,
      ),
  ],
);

/// Holds the next backend call of a name until released.
final class _Hold {
  _Hold(FakeAudioBackend backend, this.name) {
    backend.gate = (call) {
      if (call.name != name || _done) return Future.value();
      _done = true;
      return _release.future;
    };
  }

  final String name;
  bool _done = false;
  final _release = Completer<void>();

  Future<void> release() async {
    _release.complete();
    await pumpEventQueue();
  }
}

final class _Rig {
  _Rig() {
    source
      ..add(_book(_a, 2, _m(30)))
      ..add(_book(_b, 1, _m(60)));
    backend = FakeAudioBackend(
      clock,
      durations: {
        '/books/$_a/1.mp3': _m(30),
        '/books/$_a/2.mp3': _m(30),
        '/books/$_b/1.mp3': _m(60),
      },
    );
    store = FakePlaybackStore(clock, {
      _a: _m(60).inMilliseconds,
      _b: _m(60).inMilliseconds,
    });
    engine = PlaybackEngine(
      backend: backend,
      store: store,
      source: source,
      clock: clock,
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

  Future<void> loadAndPlay(String id) async {
    await engine.load(id);
    await engine.play();
    await pumpEventQueue();
  }

  Future<void> advance(Duration d) async {
    clock.advance(d);
    await pumpEventQueue();
  }

  Future<int> storedMs(String id) async => (await store.load(id))!.positionMs;

  /// The engine is back to "no book" and the backend holds nothing.
  void expectNoBook() {
    expect(state, PlaybackState.initial);
    expect(backend.status, BackendStatus.idle);
    expect(backend.sources, isEmpty);
  }
}

Future<_Rig> _playingA() async {
  final rig = _Rig();
  await rig.store.savePosition(_a, _m(10).inMilliseconds);
  await rig.loadAndPlay(_a);
  return rig;
}

void main() {
  group('unload', () {
    test(
      'stops a playing book, saves its position and leaves no book',
      () async {
        final rig = await _playingA();
        await rig.advance(_s(20));
        final flushes = rig.store.flushCount;

        await rig.engine.unload(_a);

        rig.expectNoBook();
        expect(await rig.storedMs(_a), (_m(10) + _s(20)).inMilliseconds);
        expect(rig.store.flushCount, greaterThan(flushes));
        expect((await rig.store.load(_a))!.lastPauseAt, isNotNull);
        expect(rig.backend.callsNamed('stop'), hasLength(1));
        expect(rig.backend.maxCallsInFlight, 1);
      },
    );

    test('later ticks and commands of the old book change nothing', () async {
      final rig = await _playingA();
      await rig.engine.unload(_a);
      final seen = rig.states.length;

      await rig.advance(_s(30));
      await rig.engine.play();
      await rig.engine.seek(_m(5));
      await rig.engine.nextChapter();
      await pumpEventQueue();

      rig.expectNoBook();
      expect(rig.states.length, seen);
    });

    test('another book is a no-op', () async {
      final rig = await _playingA();
      final calls = rig.backend.calls.length;

      await rig.engine.unload(_b);
      await rig.engine.unload('unknown');

      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.bookId, _a);
      expect(rig.backend.calls.length, calls);
    });

    test('without a book it is a no-op', () async {
      final rig = _Rig();
      await rig.engine.unload(_a);
      expect(rig.state, PlaybackState.initial);
      expect(rig.backend.calls, isEmpty);
    });

    test('twice in a row: the second is a no-op', () async {
      final rig = await _playingA();
      await Future.wait([rig.engine.unload(_a), rig.engine.unload(_a)]);
      await rig.engine.unload(_a);
      rig.expectNoBook();
      expect(rig.backend.callsNamed('stop'), hasLength(1));
    });

    test('during a load: the load stops and no book is left', () async {
      final rig = _Rig();
      final hold = _Hold(rig.backend, 'load');
      final load = rig.engine.load(_b);
      final play = rig.engine.play();
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.loading);

      final unload = rig.engine.unload(_b);
      await hold.release();
      await Future.wait([load, play, unload]);

      rig.expectNoBook();
      expect(rig.backend.callsNamed('play'), isEmpty);
      expect(rig.backend.maxCallsInFlight, 1);
    });

    test('of a book still queued behind a load: it never loads', () async {
      final rig = await _playingA();
      final hold = _Hold(rig.backend, 'pause');
      final pause = rig.engine.pause();
      final load = rig.engine.load(_b);
      final unload = rig.engine.unload(_b);
      await hold.release();
      await Future.wait([pause, load, unload]);

      rig.expectNoBook();
      expect(
        rig.backend.callsNamed('load').map((c) => c.args.first),
        hasLength(1),
        reason: 'only a was ever loaded',
      );
    });

    test(
      'of the previous book after a new load is requested is a no-op',
      () async {
        final rig = await _playingA();
        final load = rig.engine.load(_b);
        final unload = rig.engine.unload(_a);
        await Future.wait([load, unload]);
        await rig.engine.play();
        await pumpEventQueue();

        expect(rig.state.bookId, _b);
        expect(rig.state.status, PlaybackStatus.playing);
      },
    );

    test('during a seek: the seek ends, then the book is unloaded', () async {
      final rig = await _playingA();
      final hold = _Hold(rig.backend, 'seek');
      final seek = rig.engine.seek(_m(40));
      final later = rig.engine.seek(_m(45));
      await pumpEventQueue();

      final unload = rig.engine.unload(_a);
      await hold.release();
      await Future.wait([seek, later, unload]);

      rig.expectNoBook();
      expect(rig.backend.callsNamed('seek'), hasLength(1));
      expect(rig.backend.maxCallsInFlight, 1);
    });

    test('while buffering', () async {
      final rig = await _playingA();
      rig.backend.simulateBuffering(true);
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.buffering);

      await rig.engine.unload(_a);

      rig.expectNoBook();
      expect(await rig.storedMs(_a), _m(10).inMilliseconds);
    });

    test('in a file error: the error goes with the book', () async {
      final rig = await _playingA();
      rig.backend.injectError(
        const BackendError(BackendErrorKind.decode, fileIndex: 0),
      );
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.error);

      await rig.engine.unload(_a);

      rig.expectNoBook();
      expect(rig.state.error, isNull);
    });

    test('in an error from opening (missing files)', () async {
      final rig = _Rig();
      rig.source.markMissing(_b, {0});
      await rig.engine.load(_b);
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.error);
      expect(rig.state.bookId, _b);

      await rig.engine.unload(_b);

      expect(rig.state, PlaybackState.initial);
    });

    test('a later load plays again, from the saved position', () async {
      final rig = await _playingA();
      await rig.advance(_s(20));
      await rig.engine.unload(_a);

      await rig.loadAndPlay(_a);

      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, greaterThanOrEqualTo(_m(10)));
      expect(rig.state.position, lessThanOrEqualTo(_m(10) + _s(20)));
    });

    test('the media session publishes the idle state', () async {
      final rig = await _playingA();
      final port = FakeMediaSessionPort();
      final controller = MediaSessionController(
        engine: rig.engine,
        port: port,
        clock: rig.clock,
        options: const MediaSessionOptions(
          platform: MediaSessionPlatform.android,
        ),
      )..start();
      addTearDown(controller.dispose);
      expect(port.state!.visible, isTrue);

      await rig.engine.unload(_a);
      await pumpEventQueue();

      expect(port.state!.visible, isFalse);
      expect(port.state!.processing, MediaSessionProcessing.idle);

      // Loading the same book again publishes its item again.
      final items = port.items.length;
      await rig.loadAndPlay(_a);
      expect(port.items.length, greaterThan(items));
      expect(port.state!.visible, isTrue);
    });

    test('after dispose it is a no-op', () async {
      final rig = await _playingA();
      await rig.engine.dispose();
      await rig.engine.unload(_a);
      expect(rig.backend.callsNamed('stop'), isEmpty);
    });
  });
}
