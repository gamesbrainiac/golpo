/// Step definitions for the `sleep-timer` domain features. Every step throws
/// until the task named by its scenario's `@wip` tag (PLY-406 and later)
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
        shakes: (ctx.state['shakeSource'] = ManualShakeSource()) as ShakeSource,
      ))
      as SleepTimer;
}

/// A ten hour book, so the end of the book never races the timer.
PlaybackWorld _longBook(ScenarioContext ctx) {
  final world = PlaybackWorld.of(ctx);
  if (world.maybeEngine == null) world.defineBook(const [Duration(hours: 10)]);
  return world;
}

/// Two 10 minute chapters in a 20 minute book, playing with [minutes]
/// left in the first, and the end-of-chapter timer started.
Future<void> _selectEndOfChapter(ScenarioContext ctx, int minutes) async {
  final world = PlaybackWorld.of(ctx)
    ..defineBook(
      const [Duration(minutes: 20)],
      chapters: const [
        PlayableChapter(
          index: 0,
          title: 'One',
          start: Duration.zero,
          end: Duration(minutes: 10),
        ),
        PlayableChapter(
          index: 1,
          title: 'Two',
          start: Duration(minutes: 10),
          end: Duration(minutes: 20),
        ),
      ],
    );
  ctx.state['chapterEnd'] = const Duration(minutes: 10);
  await world.seek(Duration(minutes: 10 - minutes));
  await world.play();
  _timer(ctx).startEndOfChapter();
}

void _expectStoppedAtChapterEnd(ScenarioContext ctx) {
  final world = PlaybackWorld.of(ctx);
  final end = ctx.state['chapterEnd']! as Duration;
  expect(_timer(ctx).state.status, SleepTimerStatus.expired);
  expect(world.state.status, PlaybackStatus.paused);
  expect(world.state.position, lessThanOrEqualTo(end));
  expect(world.state.position, greaterThan(end - const Duration(seconds: 1)));
}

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
      (ctx, args) => _selectEndOfChapter(ctx, args[0]! as int),
    )
    ..define(
      'end of chapter is selected',
      (ctx, args) => _selectEndOfChapter(ctx, 4),
    )
    ..define('the chapter ends', (ctx, args) async {
      final world = PlaybackWorld.of(ctx);
      final end = ctx.state['chapterEnd']! as Duration;
      // One second at a time, so the pause lands before the next second.
      for (var i = 0; i < 3600 && world.state.position < end; i++) {
        if (world.state.status != PlaybackStatus.playing) break;
        await world.advance(const Duration(seconds: 1));
      }
      await world.advance(const Duration(seconds: 2));
    })
    ..define('playback stops and the next chapter does not start', (ctx, args) {
      _expectStoppedAtChapterEnd(ctx);
    })
    ..define('the user changes the speed to {double}', (ctx, args) async {
      final world = PlaybackWorld.of(ctx);
      await world.engine.setSpeed(args[0]! as double);
      await world.advance(Duration.zero);
    })
    ..define('playback still stops at the chapter end', (ctx, args) async {
      final world = PlaybackWorld.of(ctx);
      final timer = _timer(ctx);
      final end = ctx.state['chapterEnd']! as Duration;
      expect(timer.state.targetEnd, end);
      // 4 minutes of book at 2x is 2 real minutes.
      expect(timer.remaining, const Duration(minutes: 2));
      for (var i = 0; i < 3600 && world.state.position < end; i++) {
        if (world.state.status != PlaybackStatus.playing) break;
        await world.advance(const Duration(seconds: 1));
      }
      await world.advance(const Duration(seconds: 2));
      _expectStoppedAtChapterEnd(ctx);
    })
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
    ..define('a timer with {int} seconds left', (ctx, args) async {
      final left = args[0]! as int;
      final world = _longBook(ctx);
      await world.play();
      final timer = _timer(ctx);
      if (ctx.state['sleepFadeOff'] == true) timer.fadeOut = false;
      timer.startCustom(1);
      await world.advance(Duration(seconds: 60 - left));
      expect(timer.remaining, Duration(seconds: left));
    })
    ..define('the timer ends', (ctx, args) async {
      final world = PlaybackWorld.of(ctx);
      final timer = _timer(ctx);
      while (timer.state.status == SleepTimerStatus.running) {
        await world.advance(const Duration(seconds: 1));
      }
    })
    ..define(
      'volume ramps to silence, playback pauses, and the next play uses normal volume',
      (ctx, args) async {
        final world = PlaybackWorld.of(ctx);
        final volumes = [
          for (final c in world.backend.callsNamed('setVolume'))
            c.args.single! as double,
        ];
        expect(volumes.length, greaterThan(2));
        expect(volumes.first, lessThan(1.0));
        for (var i = 1; i < volumes.length - 1; i++) {
          expect(volumes[i], lessThanOrEqualTo(volumes[i - 1]));
          expect(volumes[i - 1] - volumes[i], lessThanOrEqualTo(1 / 30 + 1e-9));
        }
        expect(volumes[volumes.length - 2], 0.0);
        expect(world.state.status, PlaybackStatus.paused);
        expect(world.backend.volume, 1.0);
        await world.play();
        expect(world.backend.volume, 1.0);
      },
    )
    ..define('fade-out is off', (ctx, args) {
      ctx.state['sleepFadeOff'] = true;
    })
    ..define('playback pauses at once', (ctx, args) async {
      final world = PlaybackWorld.of(ctx);
      expect(world.state.status, PlaybackStatus.paused);
      expect(world.backend.callsNamed('setVolume'), isEmpty);
      expect(world.backend.volume, 1.0);
    })
    ..define('a {int} minute timer with {int} seconds left', (ctx, args) async {
      final minutes = args[0]! as int;
      final left = args[1]! as int;
      final world = _longBook(ctx);
      await world.play();
      final timer = _timer(ctx)..startCustom(minutes);
      await world.advance(Duration(minutes: minutes) - Duration(seconds: left));
      expect(timer.remaining, Duration(seconds: left));
      ctx.state['sleepChosen'] = Duration(minutes: minutes);
    })
    ..define('shake-to-extend is on', (ctx, args) {
      _timer(ctx).shakeToExtend = true;
    })
    ..define('shake-to-extend is off', (ctx, args) {
      _timer(ctx).shakeToExtend = false;
    })
    ..define('the user shakes the phone', (ctx, args) async {
      final timer = _timer(ctx);
      final world = PlaybackWorld.of(ctx);
      ctx.state['sleepBefore'] = (timer.state, world.state.status);
      (ctx.state['shakeSource']! as ManualShakeSource).shake();
      await world.advance(Duration.zero);
    })
    ..define(
      'the timer is extended by {int} minutes and the fade is cancelled',
      (ctx, args) async {
        final world = PlaybackWorld.of(ctx);
        final timer = _timer(ctx);
        final chosen = Duration(minutes: args[0]! as int);
        expect(ctx.state['sleepChosen'], chosen);
        expect(timer.state.status, SleepTimerStatus.running);
        expect(timer.remaining, chosen + const Duration(seconds: 40));
        expect(world.backend.volume, 1.0);
        // No fade is pending: the next 40 seconds leave the volume alone.
        await world.advance(const Duration(seconds: 40));
        expect(world.backend.callsNamed('setVolume'), isEmpty);
        expect(world.state.status, PlaybackStatus.playing);
      },
    )
    ..define('the timer fired {int} seconds ago', (ctx, args) async {
      final world = _longBook(ctx);
      await world.play();
      final timer = _timer(ctx)..startCustom(1);
      await world.advance(const Duration(minutes: 1));
      await world.advance(Duration(seconds: args[0]! as int));
      expect(timer.state.status, SleepTimerStatus.expired);
      expect(world.state.status, PlaybackStatus.paused);
    })
    ..define('playback resumes and a new timer starts', (ctx, args) {
      final world = PlaybackWorld.of(ctx);
      final state = _timer(ctx).state;
      expect(world.state.status, PlaybackStatus.playing);
      expect(state.status, SleepTimerStatus.running);
      expect(state.total, const Duration(minutes: 1));
      expect(state.remaining, const Duration(minutes: 1));
    })
    ..define(
      'iOS and the timer fired while the app is in the background and still running',
      (ctx, args) async {
        // The app still runs, so the shake source delivers; the suspended
        // branch is a source that delivers nothing (device-only check).
        ctx.state['platform'] = 'ios';
        final world = _longBook(ctx);
        await world.play();
        final timer = _timer(ctx)..startCustom(1);
        await world.advance(const Duration(minutes: 1, seconds: 10));
        expect(timer.state.status, SleepTimerStatus.expired);
      },
    )
    ..define('nothing changes', (ctx, args) {
      final (before, status) =
          ctx.state['sleepBefore']! as (SleepTimerState, PlaybackStatus);
      expect(_timer(ctx).state, before);
      expect(PlaybackWorld.of(ctx).state.status, status);
    })
    ..define(
      'auto-activate is on with a {word} to {word} window and a {int} minute duration',
      (ctx, args) {
        final window = SleepTimerWindow(
          enabled: true,
          startMinute: _minuteOfDay(args[0]! as String),
          endMinute: _minuteOfDay(args[1]! as String),
          duration: Duration(minutes: args[2]! as int),
        );
        _longBook(ctx);
        _timer(ctx).autoWindow = window;
      },
    )
    ..define('playback is started at {word}', (ctx, args) async {
      final world = _longBook(ctx);
      final timer = _timer(ctx);
      // The fake clock starts at midnight; its readings stand for local time.
      final at = _minuteOfDay(args[0]! as String);
      await world.advance(Duration(minutes: at));
      expect(timer.state.status, SleepTimerStatus.idle);
      await world.play();
    })
    ..define('a {int} minute timer starts', (ctx, args) {
      final minutes = args[0]! as int;
      final state = _timer(ctx).state;
      expect(state.status, SleepTimerStatus.running);
      expect(state.total, Duration(minutes: minutes));
      expect(state.remaining, Duration(minutes: minutes));
    })
    ..define('no timer starts', (ctx, args) {
      expect(_timer(ctx).state.status, SleepTimerStatus.idle);
    });
}

/// "23:15" as minutes of the day.
int _minuteOfDay(String hhmm) {
  final parts = hhmm.split(':');
  return int.parse(parts[0]) * 60 + int.parse(parts[1]);
}
