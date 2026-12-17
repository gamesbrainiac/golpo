@Tags(['playback-background'])
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

Duration _s(int s) => Duration(seconds: s);
Duration _m(int m) => Duration(minutes: m);

const _book = 'book';
const _other = 'other';

PlayableBook _playable(String id) => PlayableBook(
  id: id,
  title: 'Title $id',
  files: [
    PlayableFile(
      index: 0,
      location: '/books/$id/1.mp3',
      duration: const Duration(hours: 1),
    ),
  ],
);

final class _Rig {
  _Rig() {
    source
      ..add(_playable(_book))
      ..add(_playable(_other));
    backend = FakeAudioBackend(
      clock,
      durations: {
        '/books/$_book/1.mp3': const Duration(hours: 1),
        '/books/$_other/1.mp3': const Duration(hours: 1),
      },
    );
    engine = PlaybackEngine(
      backend: backend,
      store: FakePlaybackStore(clock, {
        _book: const Duration(hours: 1).inMilliseconds,
        _other: const Duration(hours: 1).inMilliseconds,
      }),
      source: source,
      clock: clock,
      settings: settings,
      activateSession: port.activate,
    );
    controller = AudioSessionController(
      engine: engine,
      port: port,
      settings: settings,
    );
  }

  final clock = FakeClock();
  final source = FakeBookSource();
  final port = FakeAudioSessionPort();
  final settings = InMemoryPlaybackSettingsStore();
  late final FakeAudioBackend backend;
  late final PlaybackEngine engine;
  late final AudioSessionController controller;

  Future<void> settle() async {
    await pumpEventQueue();
    await controller.idle;
    await pumpEventQueue();
  }

  /// Plays [id] for a minute.
  Future<void> play([String id = _book]) async {
    await controller.start();
    await engine.load(id);
    await engine.play();
    await advance(_m(1));
    expect(engine.state.status, PlaybackStatus.playing);
  }

  Future<void> advance(Duration by) async {
    clock.advance(by);
    await pumpEventQueue();
  }

  Future<void> begin(InterruptionKind kind) async {
    port.beginInterruption(kind);
    await settle();
  }

  Future<void> end(InterruptionKind kind) async {
    port.endInterruption(kind);
    await settle();
  }

  PlaybackStatus get status => engine.state.status;
}

void main() {
  late _Rig rig;

  setUp(() => rig = _Rig());
  tearDown(() async {
    await rig.controller.dispose();
    await rig.engine.dispose();
  });

  group('transient interruptions', () {
    test('pause, then resume with smart rewind when allowed', () async {
      await rig.play();
      await rig.begin(InterruptionKind.pause);
      expect(rig.status, PlaybackStatus.paused);
      expect(rig.controller.resumePending, isTrue);
      final at = rig.engine.state.position;
      await rig.advance(_m(2));
      await rig.end(InterruptionKind.pause);
      expect(rig.status, PlaybackStatus.playing);
      expect(rig.engine.state.position, at - _s(10));
    });

    test('an end without permission to resume keeps the book paused', () async {
      await rig.play();
      await rig.begin(InterruptionKind.pause);
      await rig.end(InterruptionKind.unknown);
      expect(rig.status, PlaybackStatus.paused);
      expect(rig.controller.resumePending, isFalse);
    });

    test('a book that was paused before the call stays paused', () async {
      await rig.play();
      await rig.engine.pause();
      await rig.begin(InterruptionKind.pause);
      await rig.end(InterruptionKind.pause);
      expect(rig.status, PlaybackStatus.paused);
    });

    test(
      'the user playing and pausing during the call cancels the resume',
      () async {
        await rig.play();
        await rig.begin(InterruptionKind.pause);
        await rig.engine.play();
        await rig.settle();
        await rig.engine.pause();
        await rig.settle();
        expect(rig.controller.resumePending, isFalse);
        await rig.end(InterruptionKind.pause);
        expect(rig.status, PlaybackStatus.paused);
      },
    );

    test('another book loaded during the call is not started', () async {
      await rig.play();
      await rig.begin(InterruptionKind.pause);
      await rig.engine.load(_other);
      await rig.settle();
      await rig.end(InterruptionKind.pause);
      expect(rig.engine.state.bookId, _other);
      expect(rig.engine.state.isPlaying, isFalse);
    });

    test('headphones unplugged during the call cancel the resume', () async {
      await rig.play();
      await rig.begin(InterruptionKind.pause);
      rig.port.disconnectOutput();
      await rig.settle();
      await rig.end(InterruptionKind.pause);
      expect(rig.status, PlaybackStatus.paused);
    });
  });

  group('permanent loss', () {
    test('pauses and never resumes', () async {
      await rig.play();
      await rig.begin(InterruptionKind.unknown);
      expect(rig.status, PlaybackStatus.paused);
      await rig.end(InterruptionKind.pause);
      expect(rig.status, PlaybackStatus.paused);
    });

    test('is ignored while mixing with others', () async {
      await rig.settings.setMixWithOthers(on: true);
      await rig.play();
      await rig.begin(InterruptionKind.unknown);
      expect(rig.status, PlaybackStatus.playing);
    });

    test(
      'while mixing, a playing book takes the session back (PLY-605)',
      () async {
        await rig.settings.setMixWithOthers(on: true);
        await rig.play();
        final before = rig.port.activations;
        rig.port.otherAppTakesFocus();
        await rig.settle();
        expect(rig.status, PlaybackStatus.playing);
        expect(rig.port.activations, before + 1);
        expect(rig.port.otherAudioPlaying, isTrue);
      },
    );

    test(
      'while mixing, a paused book does not take the session back',
      () async {
        await rig.settings.setMixWithOthers(on: true);
        await rig.play();
        await rig.engine.pause();
        final before = rig.port.activations;
        rig.port.otherAppTakesFocus();
        await rig.settle();
        expect(rig.status, PlaybackStatus.paused);
        expect(rig.port.activations, before);
      },
    );

    test('without mixing, the loss never takes the session back', () async {
      await rig.play();
      final before = rig.port.activations;
      rig.port.otherAppTakesFocus();
      await rig.settle();
      expect(rig.status, PlaybackStatus.paused);
      expect(rig.port.activations, before);
    });
  });

  group('ducking', () {
    test('lowers and restores the volume without pausing', () async {
      await rig.play();
      await rig.begin(InterruptionKind.duck);
      expect(rig.backend.volume, PlaybackEngine.duckVolume);
      expect(rig.status, PlaybackStatus.playing);
      await rig.end(InterruptionKind.duck);
      expect(rig.backend.volume, 1.0);
    });

    test('a full loss after a duck restores the volume', () async {
      await rig.play();
      await rig.begin(InterruptionKind.duck);
      await rig.begin(InterruptionKind.pause);
      expect(rig.backend.volume, 1.0);
      expect(rig.engine.ducked, isFalse);
      await rig.end(InterruptionKind.pause);
      expect(rig.status, PlaybackStatus.playing);
      expect(rig.backend.volume, 1.0);
    });
  });

  group('becoming noisy', () {
    test('pauses and does not resume when the output returns', () async {
      await rig.play();
      rig.port.output = FakeOutput.wiredHeadphones;
      rig.port.disconnectOutput();
      await rig.settle();
      expect(rig.status, PlaybackStatus.paused);
      rig.port.connectOutput(FakeOutput.wiredHeadphones);
      await rig.advance(_m(1));
      await rig.settle();
      expect(rig.status, PlaybackStatus.paused);
    });
  });

  group('session configuration and activation', () {
    test('start configures from the saved setting', () async {
      await rig.settings.setMixWithOthers(on: true);
      await rig.controller.start();
      expect(rig.port.configurations, [
        const AudioSessionSettings(mixWithOthers: true),
      ]);
    });

    test('a changed setting is saved and applied at once', () async {
      await rig.controller.start();
      await rig.controller.setMixWithOthers(on: true);
      expect(await rig.settings.mixWithOthers(), isTrue);
      expect(rig.port.settings.mixWithOthers, isTrue);
      await rig.controller.setMixWithOthers(on: false);
      expect(rig.port.configurations, const [
        AudioSessionSettings(),
        AudioSessionSettings(mixWithOthers: true),
        AudioSessionSettings(),
      ]);
    });

    test('playing stops other audio unless mixing', () async {
      rig.port.otherAudioPlaying = true;
      await rig.play();
      expect(rig.port.otherAudioPlaying, isFalse);
    });

    test('a refused activation leaves the book paused', () async {
      await rig.controller.start();
      await rig.engine.load(_book);
      rig.port.refuseActivation = true;
      await rig.engine.play();
      await pumpEventQueue();
      expect(rig.status, PlaybackStatus.ready);
      expect(rig.backend.status.playing, isFalse);
      expect(rig.backend.callsNamed('play'), isEmpty);
      rig.port.refuseActivation = false;
      await rig.engine.play();
      expect(rig.status, PlaybackStatus.playing);
    });

    test(
      'a refused activation keeps the smart rewind for the next play',
      () async {
        await rig.play();
        await rig.engine.pause();
        final at = rig.engine.state.position;
        await rig.advance(_m(2));
        rig.port.refuseActivation = true;
        await rig.engine.play();
        expect(rig.engine.state.position, at);
        rig.port.refuseActivation = false;
        await rig.engine.play();
        expect(rig.engine.state.position, at - _s(10));
      },
    );
  });
}
