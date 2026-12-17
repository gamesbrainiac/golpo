// Mixing with other audio and the media notification (PLY-605, first device
// test step 13.17): with "Mix with other audio" on, another app that starts
// or restarts its music takes the audio focus for good. The book must keep
// playing with its session active and its notification posted, also after
// the other app pauses again. audio_service posts the notification (in the
// foreground) on the change to playing and detaches it only on a change to
// not playing or idle, so "posted" is: no published state since the book
// started is paused, idle or stopped. "Active" is: the platform session was
// activated again after the loss (the mixing focus request, which leaves
// the other app playing). The wiring is the app's: the real engine with
// the session port as its activation, the real AudioSessionController and
// the real handler, on golpo_core's fakes.
import 'dart:async';

import 'package:audio_service/audio_service.dart' as svc;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/audio/golpo_audio_handler.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

const _book = 'beacon';
const _file = '/books/$_book/1.m4b';
const _length = Duration(hours: 3);

final class _Rig {
  _Rig() {
    source.add(
      const PlayableBook(
        id: _book,
        title: 'The Beacon Second Reader',
        author: 'James Hiram Fassett',
        files: [PlayableFile(index: 0, location: _file, duration: _length)],
      ),
    );
    backend = FakeAudioBackend(clock, durations: {_file: _length});
    engine = PlaybackEngine(
      backend: backend,
      store: FakePlaybackStore(clock, {_book: _length.inMilliseconds}),
      source: source,
      clock: clock,
      settings: settings,
      activateSession: port.activate,
    );
    session = AudioSessionController(
      engine: engine,
      port: port,
      settings: settings,
    );
    handler = GolpoAudioHandler(
      platform: MediaSessionPlatform.android,
      clock: clock,
      coverExists: (_) => false,
    );
  }

  final clock = FakeClock();
  final source = FakeBookSource();
  final port = FakeAudioSessionPort();
  final settings = InMemoryPlaybackSettingsStore();
  late final FakeAudioBackend backend;
  late final PlaybackEngine engine;
  late final AudioSessionController session;
  late final GolpoAudioHandler handler;

  /// Every state the handler published since [play] started the book.
  final List<svc.PlaybackState> published = [];
  StreamSubscription<svc.PlaybackState>? _recording;

  svc.PlaybackState get state => handler.playbackState.value;

  /// Music plays in another app, mixing is [mix], and the book is played
  /// from the app (wired like `mediaSessionProvider`).
  Future<void> play({required bool mix}) async {
    await settings.setMixWithOthers(on: mix);
    port.otherAudioPlaying = true;
    await session.start();
    await handler.attach(engine);
    await engine.load(_book);
    await engine.play();
    await settle();
    _recording = handler.playbackState.skip(1).listen(published.add);
  }

  Future<void> settle() async {
    await pumpEventQueue();
    await session.idle;
    await pumpEventQueue();
  }

  /// The other app starts its music again: a permanent focus loss.
  Future<void> otherAppRestartsMusic() async {
    port.otherAppTakesFocus();
    await settle();
  }

  /// The other app pauses its music. Android tells the app that lost the
  /// focus for good nothing about it.
  Future<void> otherAppPauses() async {
    port.otherAudioPlaying = false;
    await settle();
  }

  Future<void> dispose() async {
    await _recording?.cancel();
    await session.dispose();
    await handler.detach();
    await engine.dispose();
  }
}

/// The notification is posted and in the foreground: playing and ready.
Matcher get _posted => isA<svc.PlaybackState>()
    .having((s) => s.playing, 'playing', isTrue)
    .having(
      (s) => s.processingState,
      'processingState',
      svc.AudioProcessingState.ready,
    );

void main() {
  late _Rig rig;
  setUp(() => rig = _Rig());
  tearDown(() => rig.dispose());

  group('mixing on', () {
    test(
      'the book and the music both play, the notification is posted',
      () async {
        await rig.play(mix: true);
        expect(rig.port.otherAudioPlaying, isTrue);
        expect(rig.engine.state.status, PlaybackStatus.playing);
        expect(rig.state, _posted);
      },
    );

    test('music restarted in another app: the session stays active and the '
        'notification stays posted', () async {
      await rig.play(mix: true);
      final activations = rig.port.activations;

      await rig.otherAppRestartsMusic();

      expect(rig.engine.state.status, PlaybackStatus.playing);
      expect(rig.port.otherAudioPlaying, isTrue, reason: 'both play');
      expect(
        rig.port.activations,
        activations + 1,
        reason: 'the session is activated again after the loss',
      );
      expect(rig.port.settings.mixWithOthers, isTrue);
      expect(rig.state, _posted);
      expect(rig.published, everyElement(_posted));
    });

    test(
      'the other app pauses again: the notification is still posted',
      () async {
        await rig.play(mix: true);
        await rig.otherAppRestartsMusic();
        await rig.otherAppPauses();
        rig.clock.advance(const Duration(minutes: 1));
        await rig.settle();

        expect(rig.engine.state.status, PlaybackStatus.playing);
        expect(rig.state, _posted);
        expect(rig.published, everyElement(_posted));
      },
    );

    test('every restart of the music takes the session back', () async {
      await rig.play(mix: true);
      final activations = rig.port.activations;
      for (var i = 0; i < 3; i++) {
        await rig.otherAppRestartsMusic();
        await rig.otherAppPauses();
      }
      expect(rig.port.activations, activations + 3);
      expect(rig.state, _posted);
    });

    test(
      'paused by the listener, the loss leaves the paused card alone',
      () async {
        await rig.play(mix: true);
        await rig.handler.pause();
        await rig.settle();
        final activations = rig.port.activations;

        await rig.otherAppRestartsMusic();

        expect(rig.port.activations, activations);
        expect(rig.engine.state.status, PlaybackStatus.paused);
        expect(rig.state.playing, isFalse);
        expect(rig.state.processingState, svc.AudioProcessingState.ready);
      },
    );
  });

  test('mixing off: the music stops the book and the notification detaches '
      '(paused)', () async {
    await rig.play(mix: false);
    expect(rig.port.otherAudioPlaying, isFalse);
    final activations = rig.port.activations;

    await rig.otherAppRestartsMusic();

    expect(rig.engine.state.status, PlaybackStatus.paused);
    expect(rig.port.activations, activations);
    expect(rig.state.playing, isFalse);
  });
}
