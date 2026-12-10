/// Real steps for interruptions, becoming noisy and mixing (PLY-204): an
/// [AudioSessionController] on the scenario's real engine, driven by the
/// world's [FakeAudioSessionPort] (the platform session).
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

import 'playback_world.dart';
import 'registry.dart';

/// The audio session controller of one scenario, on its [PlaybackWorld].
final class AudioSessionWorld {
  AudioSessionWorld._(this.playback);

  /// The world of [ctx].
  static AudioSessionWorld of(ScenarioContext ctx) =>
      (ctx.state['audioSessionWorld'] ??= AudioSessionWorld._(
            PlaybackWorld.of(ctx),
          ))
          as AudioSessionWorld;

  /// The engine world.
  final PlaybackWorld playback;

  AudioSessionController? _controller;

  /// The fake platform session.
  FakeAudioSessionPort get port => playback.session;

  /// A position remembered between steps.
  Duration? remembered;

  /// The backend volume while a short sound was playing.
  double? volumeWhileDucked;

  /// The controller, started on first use (after the book exists).
  Future<AudioSessionController> controller() async {
    final existing = _controller;
    if (existing != null) return existing;
    playback.ensureBook();
    final controller = _controller = AudioSessionController(
      engine: playback.engine,
      port: port,
      settings: playback.settings,
    );
    await controller.start();
    return controller;
  }

  /// Lets the controller handle what the platform reported.
  Future<void> settle() async {
    await pumpEventQueue();
    await (await controller()).idle;
    await pumpEventQueue();
  }

  /// Plays the book for a few seconds, with the controller listening.
  Future<void> playing() async {
    await controller();
    await playback.play();
    await playback.advance(const Duration(seconds: 3));
    expectPlaying();
  }

  /// The platform reports an interruption of [kind].
  Future<void> begin(InterruptionKind kind) async {
    await controller();
    port.beginInterruption(kind);
    await settle();
  }

  /// The platform reports the end of an interruption of [kind].
  Future<void> end(InterruptionKind kind) async {
    port.endInterruption(kind);
    await settle();
  }

  /// The current output goes away.
  Future<void> disconnect() async {
    await controller();
    port.disconnectOutput();
    await settle();
  }

  /// The engine plays and sound is produced.
  void expectPlaying() {
    expect(playback.state.status, PlaybackStatus.playing);
    expect(playback.backend.status.isSounding, isTrue);
  }

  /// The engine is paused and no sound is produced.
  void expectPaused() {
    expect(playback.state.status, PlaybackStatus.paused);
    expect(playback.backend.status.playing, isFalse);
  }

  /// Stays paused at the same position while [time] passes.
  Future<void> expectStaysPaused([
    Duration time = const Duration(minutes: 1),
  ]) async {
    expectPaused();
    final at = playback.state.position;
    await playback.advance(time);
    await settle();
    expectPaused();
    expect(playback.state.position, at);
  }
}

AudioSessionWorld _a(ScenarioContext ctx) => AudioSessionWorld.of(ctx);

/// Registers the audio focus, becoming-noisy and mixing steps.
void registerPlaybackAudioSessionSteps(StepRegistry registry) {
  registry
    // Audio focus and interruptions.
    ..when('a call starts', (ctx, args) async {
      final a = _a(ctx);
      a.remembered = a.playback.state.position;
      await a.begin(InterruptionKind.pause);
    })
    ..then('playback pauses and the position is saved', (ctx, args) async {
      final a = _a(ctx)..expectPaused();
      final w = a.playback;
      expect(w.state.position, a.remembered);
      expect(
        w.store.durablePositions[PlaybackWorld.bookId],
        w.state.position.inMilliseconds,
      );
      final saved = await w.store.load(PlaybackWorld.bookId);
      expect(saved!.lastPauseAt, w.clock.now());
      expect((await a.controller()).resumePending, isTrue);
    })
    ..given('playback was paused by a call and the call ends', (
      ctx,
      args,
    ) async {
      final a = _a(ctx);
      await a.playing();
      await a.playback.advance(const Duration(minutes: 1));
      await a.begin(InterruptionKind.pause);
      a
        ..expectPaused()
        ..remembered = a.playback.state.position;
      // A two-minute call.
      await a.playback.advance(const Duration(minutes: 2));
      a.expectPaused();
    })
    ..when(
      'the system signals that resuming is allowed',
      (ctx, args) => _a(ctx).end(InterruptionKind.pause),
    )
    ..then('playback resumes', (ctx, args) async {
      final a = _a(ctx)..expectPlaying();
      // Smart rewind as after any pause: two minutes paused rewinds 10 s.
      final from = a.remembered! - const Duration(seconds: 10);
      expect(a.playback.state.position, from);
      await a.playback.advance(const Duration(seconds: 1));
      expect(a.playback.state.position, from + const Duration(seconds: 1));
      expect((await a.controller()).resumePending, isFalse);
    })
    ..given('a book is playing and another app starts music', (
      ctx,
      args,
    ) async {
      final a = _a(ctx);
      await a.playing();
      a.port.otherAudioPlaying = true;
    })
    ..when(
      'focus is lost permanently',
      (ctx, args) => _a(ctx).begin(InterruptionKind.unknown),
    )
    ..then('playback pauses and does not resume by itself', (ctx, args) async {
      final a = _a(ctx)..expectPaused();
      expect((await a.controller()).resumePending, isFalse);
      // The other app stops later; the end allows no resume (iOS) or never
      // comes (Android).
      a.port.otherAudioPlaying = false;
      await a.end(InterruptionKind.unknown);
      await a.expectStaysPaused();
    })
    ..when('a notification sound requests transient ducking', (
      ctx,
      args,
    ) async {
      final a = _a(ctx);
      await a.begin(InterruptionKind.duck);
      a.volumeWhileDucked = a.playback.backend.volume;
      a.expectPlaying();
      await a.playback.advance(const Duration(seconds: 2));
      await a.end(InterruptionKind.duck);
    })
    ..then('the volume lowers briefly and then returns to normal', (ctx, args) {
      final a = _a(ctx)..expectPlaying();
      expect(a.volumeWhileDucked, PlaybackEngine.duckVolume);
      expect(a.playback.backend.volume, 1.0);
      expect(
        [for (final c in a.playback.backend.callsNamed('setVolume')) c.args],
        [
          [PlaybackEngine.duckVolume],
          [1.0],
        ],
      );
    })
    // Becoming noisy.
    ..given('a book is playing through wired headphones', (ctx, args) {
      final a = _a(ctx);
      a.port.output = FakeOutput.wiredHeadphones;
      return a.playing();
    })
    ..when('the headphones are unplugged', (ctx, args) => _a(ctx).disconnect())
    ..then('playback pauses', (ctx, args) => _a(ctx).expectPaused())
    ..given('a book is playing through a Bluetooth headset', (ctx, args) {
      final a = _a(ctx);
      a.port.output = FakeOutput.bluetooth;
      return a.playing();
    })
    ..when('the headset disconnects', (ctx, args) => _a(ctx).disconnect())
    ..then('playback pauses instead of moving to the speaker', (
      ctx,
      args,
    ) async {
      final a = _a(ctx);
      expect(a.port.output, FakeOutput.speaker);
      // Nothing plays on the speaker, now or later.
      await a.expectStaysPaused(const Duration(seconds: 5));
    })
    ..given('playback was paused because headphones were unplugged', (
      ctx,
      args,
    ) async {
      final a = _a(ctx);
      a.port.output = FakeOutput.wiredHeadphones;
      await a.playing();
      await a.disconnect();
      a.expectPaused();
    })
    ..when('they are plugged in again', (ctx, args) async {
      final a = _a(ctx);
      a.port.connectOutput(FakeOutput.wiredHeadphones);
      await a.settle();
    })
    // Silent switch and mixing.
    ..given('mixing with other audio is enabled and music is playing', (
      ctx,
      args,
    ) async {
      final a = _a(ctx);
      a.playback.ensureBook();
      await a.playback.settings.setMixWithOthers(on: true);
      final controller = await a.controller();
      expect(controller.mixWithOthers, isTrue);
      expect(a.port.settings.mixWithOthers, isTrue);
      a.port.otherAudioPlaying = true;
    })
    ..when('the user plays a book', (ctx, args) async {
      final a = _a(ctx);
      await a.controller();
      await a.playback.play();
      await a.settle();
    })
    ..then('both play and the book is not paused by the music app', (
      ctx,
      args,
    ) async {
      final a = _a(ctx)..expectPlaying();
      expect(a.port.activations, greaterThan(0));
      expect(a.port.otherAudioPlaying, isTrue);
      // The music app takes the focus again: the book keeps playing.
      a.port.otherAppTakesFocus();
      await a.settle();
      await a.playback.advance(const Duration(seconds: 5));
      a.expectPlaying();
      expect(a.port.otherAudioPlaying, isTrue);
    });
}
