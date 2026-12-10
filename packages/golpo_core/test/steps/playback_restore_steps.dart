/// Real steps for the restore after process death scenarios (PLY-208): a
/// [PlaybackRestorer] on a new engine over what the killed process left
/// durable in the store, and the media buttons of the new process.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

import 'playback_world.dart';
import 'registry.dart';

/// Kills the process: the old engine is dropped without a pause or a save,
/// its timers never fire again, and a new engine starts over the durable
/// store (see [PlaybackWorld.crash]).
void _kill(ScenarioContext ctx) {
  final world = PlaybackWorld.of(ctx);
  ctx.state['savedBeforeKill'] =
      world.store.durablePositions[PlaybackWorld.bookId];
  world.crash();
}

/// What the app does at the start of the new process: restore the last book
/// into the new engine (the app does this after the first frame, also when
/// the media service started the process without UI).
Future<RestoreOutcome> _restore(ScenarioContext ctx) async {
  final world = PlaybackWorld.of(ctx);
  final outcome = await PlaybackRestorer(
    engine: world.engine,
    store: world.store,
  ).restore();
  ctx.state['restoreOutcome'] = outcome;
  await pumpEventQueue();
  return outcome;
}

/// Registers the PLY-208 steps.
void registerPlaybackRestoreSteps(StepRegistry registry) {
  registry
    ..given('Android and the process was killed while paused at 10:00', (
      ctx,
      args,
    ) async {
      final world = PlaybackWorld.of(ctx)..ensureBook();
      await world.ensureLoaded();
      await world.engine.setSpeed(1.5);
      await world.seek(const Duration(minutes: 10));
      await world.play();
      await world.pause();
      expect(world.state.position, const Duration(minutes: 10));
      _kill(ctx);
      expect(ctx.state['savedBeforeKill'], 600000);
      expect(world.state.status, PlaybackStatus.idle);
    })
    ..when('the user presses play on a headset or the notification', (
      ctx,
      args,
    ) async {
      final world = PlaybackWorld.of(ctx);
      // The press starts the media service, which starts the app's process
      // without UI; the app restores, then attaches the media session, which
      // delivers the press (queued by audio_service until then).
      expect(await _restore(ctx), RestoreOutcome.restored);
      final session = MediaSessionController(
        engine: world.engine,
        port: FakeMediaSessionPort(),
        clock: world.clock,
        options: const MediaSessionOptions(
          platform: MediaSessionPlatform.android,
        ),
      )..start();
      final buttons = MediaButtonController(
        controller: session,
        clock: world.clock,
        openLastPlayed: () async {
          final id = await world.store.lastPlayedBookId();
          if (id == null) return;
          await world.engine.load(id);
          await world.engine.play();
        },
      );
      // The notification's play button and a headset's play key both reach
      // the handler as play.
      await buttons.press(MediaButtonEvent.play);
      await pumpEventQueue();
      buttons.dispose();
      await session.dispose();
    })
    ..then('the last book plays from 10:00', (ctx, args) async {
      final world = PlaybackWorld.of(ctx);
      expect(world.state.bookId, PlaybackWorld.bookId);
      expect(world.state.status, PlaybackStatus.playing);
      expect(world.backend.status.isSounding, isTrue);
      // Pressed right after the kill: the pause is under 10 s, so smart
      // rewind leaves the start where it was.
      expect(world.state.position, const Duration(minutes: 10));
      expect(world.state.speed, 1.5);
      await world.advance(const Duration(seconds: 2));
      expect(
        world.state.position,
        const Duration(minutes: 10, seconds: 3),
        reason: 'plays on at the restored speed of 1.5',
      );
    })
    ..given('a sleep timer was running when the process was killed', (
      ctx,
      args,
    ) async {
      final world = PlaybackWorld.of(ctx);
      await world.play();
      // The sleep timer lives only in the old process: a wall-clock timer
      // that would pause in 15 minutes.
      final engine = world.engine;
      world.clock.schedule(const Duration(minutes: 15), () {
        ctx.state['sleepTimerFired'] = true;
        engine.pause();
      });
      await world.advance(const Duration(minutes: 1));
      expect(world.state.status, PlaybackStatus.playing);
      _kill(ctx);
    })
    ..when('the app restores state', (ctx, args) async {
      expect(await _restore(ctx), RestoreOutcome.restored);
    })
    ..then('no sleep timer is active', (ctx, args) async {
      final world = PlaybackWorld.of(ctx);
      expect(world.state.status, PlaybackStatus.ready);
      // Paused after the restore with nothing scheduled: no countdown.
      expect(world.clock.pendingTimers, 0);
      // Playing past the old timer's end: nothing pauses it.
      await world.engine.play();
      await world.advance(const Duration(minutes: 20));
      expect(world.state.status, PlaybackStatus.playing);
      expect(ctx.state['sleepTimerFired'], isNull);
    });
}
