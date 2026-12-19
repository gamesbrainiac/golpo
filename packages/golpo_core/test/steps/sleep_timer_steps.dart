/// Step definitions for the `sleep-timer` domain features. Every step throws
/// until the task named by its scenario's `@wip` tag (PLY-402 to PLY-406)
/// implements it.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'playback_world.dart';
import 'registry.dart';

/// The scenario's timer, on the playback world's engine and clock.
SleepTimer _timer(ScenarioContext ctx) {
  final world = PlaybackWorld.of(ctx)..ensureBook();
  return (ctx.state['sleepTimer'] ??= SleepTimer(
        engine: world.engine,
        clock: world.clock,
      ))
      as SleepTimer;
}

/// A ten hour book, so the end of the book never races the timer.
PlaybackWorld _longBook(ScenarioContext ctx) {
  final world = PlaybackWorld.of(ctx);
  if (world.maybeEngine == null) world.defineBook(const [Duration(hours: 10)]);
  return world;
}

Never _pending(String step) => throw UnimplementedError(step);

/// Registers the steps of `features/sleep-timer` tagged `@domain`.
void registerSleepTimerSteps(StepRegistry registry) {
  registry
    ..define(
      'the user picks {int} minutes',
      (ctx, args) => _timer(ctx).startPreset(args[0]! as int),
    )
    ..define('a {int} minute countdown starts', (ctx, args) {
      final minutes = args[0]! as int;
      final state = _timer(ctx).state;
      expect(state.status, SleepTimerStatus.running);
      expect(state.total, Duration(minutes: minutes));
      expect(state.remaining, Duration(minutes: minutes));
    })
    ..define('the user enters {int} minutes', (ctx, args) {
      final t = _timer(ctx);
      try {
        t.startCustom(args[0]! as int);
        ctx.state['sleepError'] = null;
      } on SleepTimerException catch (e) {
        ctx.state['sleepError'] = e;
      }
    })
    ..define('the value is rejected with a message and no timer starts', (
      ctx,
      args,
    ) {
      final error = ctx.state['sleepError'] as SleepTimerException?;
      expect(error, isNotNull);
      expect(error!.message, isNotEmpty);
      expect(_timer(ctx).state.status, SleepTimerStatus.idle);
    })
    ..define(
      'end of chapter is selected and {int} minutes remain in the chapter',
      (ctx, args) => _pending(
        'end of chapter is selected and {int} minutes remain in the chapter',
      ),
    )
    ..define(
      'end of chapter is selected',
      (ctx, args) => _pending('end of chapter is selected'),
    )
    ..define('the chapter ends', (ctx, args) => _pending('the chapter ends'))
    ..define(
      'playback stops and the next chapter does not start',
      (ctx, args) =>
          _pending('playback stops and the next chapter does not start'),
    )
    ..define(
      'the user changes the speed to {double}',
      (ctx, args) => _pending('the user changes the speed to {double}'),
    )
    ..define(
      'playback still stops at the chapter end',
      (ctx, args) => _pending('playback still stops at the chapter end'),
    )
    ..define('a timer with {int} minutes left', (ctx, args) async {
      final world = _longBook(ctx);
      await world.play();
      _timer(ctx).startCustom(args[0]! as int);
    })
    ..define('the user pauses for {int} minutes and resumes', (
      ctx,
      args,
    ) async {
      final world = PlaybackWorld.of(ctx);
      await world.pause();
      await world.advance(Duration(minutes: args[0]! as int));
      await world.play();
    })
    ..define('{int} minutes remain', (ctx, args) {
      expect(_timer(ctx).remaining, Duration(minutes: args[0]! as int));
    })
    ..define('a {int} minute timer and speed {double}x', (ctx, args) async {
      final world = _longBook(ctx);
      await world.play();
      await world.engine.setSpeed(args[1]! as double);
      await world.advance(Duration.zero);
      expect(world.state.speed, args[1]);
      _timer(ctx).startCustom(args[0]! as int);
    })
    ..define('{int} minutes of real time pass while playing', (
      ctx,
      args,
    ) async {
      final world = PlaybackWorld.of(ctx);
      expect(world.state.status, PlaybackStatus.playing);
      await world.advance(Duration(minutes: args[0]! as int));
    })
    ..define('the timer fires', (ctx, args) {
      expect(_timer(ctx).state.status, SleepTimerStatus.expired);
      expect(PlaybackWorld.of(ctx).state.status, PlaybackStatus.paused);
    })
    ..define(
      'a timer with {int} seconds left',
      (ctx, args) => _pending('a timer with {int} seconds left'),
    )
    ..define('the timer ends', (ctx, args) => _pending('the timer ends'))
    ..define(
      'volume ramps to silence, playback pauses, and the next play uses normal volume',
      (ctx, args) => _pending(
        'volume ramps to silence, playback pauses, and the next play uses normal volume',
      ),
    )
    ..define('fade-out is off', (ctx, args) => _pending('fade-out is off'))
    ..define(
      'playback pauses at once',
      (ctx, args) => _pending('playback pauses at once'),
    )
    ..define(
      'a {int} minute timer with {int} seconds left',
      (ctx, args) => _pending('a {int} minute timer with {int} seconds left'),
    )
    ..define(
      'shake-to-extend is on',
      (ctx, args) => _pending('shake-to-extend is on'),
    )
    ..define(
      'shake-to-extend is off',
      (ctx, args) => _pending('shake-to-extend is off'),
    )
    ..define(
      'the user shakes the phone',
      (ctx, args) => _pending('the user shakes the phone'),
    )
    ..define(
      'the timer is extended by {int} minutes and the fade is cancelled',
      (ctx, args) => _pending(
        'the timer is extended by {int} minutes and the fade is cancelled',
      ),
    )
    ..define(
      'the timer fired {int} seconds ago',
      (ctx, args) => _pending('the timer fired {int} seconds ago'),
    )
    ..define(
      'playback resumes and a new timer starts',
      (ctx, args) => _pending('playback resumes and a new timer starts'),
    )
    ..define(
      'iOS and the timer fired while the app is in the background and still running',
      (ctx, args) => _pending(
        'iOS and the timer fired while the app is in the background and still running',
      ),
    )
    ..define('nothing changes', (ctx, args) => _pending('nothing changes'))
    ..define(
      'auto-activate is on with a {word} to {word} window and a {int} minute duration',
      (ctx, args) => _pending(
        'auto-activate is on with a {word} to {word} window and a {int} minute duration',
      ),
    )
    ..define(
      'playback is started at {word}',
      (ctx, args) => _pending('playback is started at {word}'),
    )
    ..define(
      'a {int} minute timer starts',
      (ctx, args) => _pending('a {int} minute timer starts'),
    )
    ..define('no timer starts', (ctx, args) => _pending('no timer starts'));
}
