/// Real steps for the iOS lock-screen and Control Centre card (PLY-212): a
/// [MediaSessionController] for iOS on the scenario's real engine, publishing
/// to a fake platform. What iOS draws from the published controls (the
/// remote commands `audio_service` enables from them) is a device matter
/// (docs/playback-device-checklist.md, checks 22 to 27).
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

import 'playback_media_session_steps.dart';
import 'playback_world.dart';
import 'registry.dart';

const OutputRoute _buds = OutputRoute(kind: OutputKind.bluetooth, name: 'Buds');

MediaSessionWorld _m(ScenarioContext ctx) => MediaSessionWorld.of(ctx);

/// The iOS session; the scenario talks about iOS from here on.
MediaSessionController _ios(ScenarioContext ctx) {
  final m = _m(ctx)..platform = MediaSessionPlatform.ios;
  return m.controller();
}

FakeMediaSessionPort _port(ScenarioContext ctx) =>
    _m(ctx).port(MediaSessionPlatform.ios);

/// What the app does when the output route changes: chapter commands follow
/// the route (`syncChapterCommandsWithRoute`).
void _setRoute(ScenarioContext ctx, OutputRoute route) {
  final controller = _ios(ctx);
  _m(ctx).route = route;
  controller.updateOptions(
    controller.options.copyWith(
      chapterCommandsOnIos: route.enablesChapterCommands,
    ),
  );
}

/// A Dracula book (three chapters, a cover) playing.
Future<void> _playingDracula(ScenarioContext ctx) async {
  final world = _m(ctx).playback;
  await defineDraculaBook(world, cover: '/library/Covers/dracula.jpg');
  await playBookAt(world, const Duration(minutes: 1));
}

Set<MediaSessionCommand> _commands(ScenarioContext ctx) =>
    _port(ctx).state!.commands;

void _expectSkipButtons(ScenarioContext ctx) {
  final commands = _commands(ctx);
  expect(commands, contains(MediaSessionCommand.rewind));
  expect(commands, contains(MediaSessionCommand.fastForward));
}

/// Registers the PLY-212 steps.
void registerPlaybackIosLockScreenSteps(StepRegistry registry) {
  registry
    ..given('a book is playing on iOS', (ctx, args) async {
      await _playingDracula(ctx);
      _ios(ctx);
      expect(_port(ctx).state!.playing, isTrue);
    })
    ..when('Control Centre is opened', (ctx, args) => _ios(ctx))
    ..then(
      'it shows cover, title, chapter and author, a scrubber, rewind, play or '
      'pause and forward',
      (ctx, args) {
        final item = _port(ctx).item!;
        final state = _port(ctx).state!;
        expect(item.artwork, Uri.file('/library/Covers/dracula.jpg'));
        expect(item.title, 'Dracula');
        expect(item.album, 'Chapter 1');
        expect(item.artist, 'Bram Stoker');
        expect(item.subtitle, 'Chapter 1 · Bram Stoker');
        // The scrubber: the length, the position on it and the seek command.
        expect(item.duration, const Duration(minutes: 10));
        expect(state.position, _m(ctx).playback.state.positionInChapter);
        expect(state.commands, contains(MediaSessionCommand.seek));
        expect(state.speed, 1.0);
        expect(state.playing, isTrue);
        expect(
          [
            for (final c in state.controls)
              if (c.enabled) c.command,
          ],
          [
            MediaSessionCommand.rewind,
            MediaSessionCommand.pause,
            MediaSessionCommand.fastForward,
          ],
        );
      },
    )
    ..given('a book plays on iOS through a Bluetooth device', (
      ctx,
      args,
    ) async {
      _m(ctx).route = _buds;
      await _playingDracula(ctx);
      _setRoute(ctx, _buds);
    })
    ..define('the lock screen card is shown', (ctx, args) async {
      // Scenarios that start here have no book yet.
      final world = _m(ctx).playback;
      if (world.maybeEngine == null) {
        world.ensureBook();
        await playBookAt(world, const Duration(minutes: 1));
      }
      _ios(ctx);
    })
    ..then('it has no output icon of its own', (ctx, args) {
      final port = _port(ctx);
      expect(port.item!.output, isNull);
      expect(port.state!.overflow, isEmpty);
      // The route is known to the app and still not on the card.
      expect(_m(ctx).route, _buds);
    })
    ..given('a Bluetooth headset is the current output on iOS', (
      ctx,
      args,
    ) async {
      await _playingDracula(ctx);
      _setRoute(ctx, _buds);
    })
    ..when('the headset next button is pressed', (ctx, args) async {
      // The command is on the card (it is what the remote command maps to).
      expect(_commands(ctx), contains(MediaSessionCommand.nextChapter));
      final buttons = MediaButtonController(
        controller: _ios(ctx),
        clock: _m(ctx).playback.clock,
      );
      await buttons.press(MediaButtonEvent.next);
      buttons.dispose();
    })
    ..given('the phone speaker is the current output on iOS', (
      ctx,
      args,
    ) async {
      await _playingDracula(ctx);
      _setRoute(ctx, OutputRoute.phoneSpeaker);
    })
    ..then('it offers rewind and forward and the chapter commands are off', (
      ctx,
      args,
    ) {
      _expectSkipButtons(ctx);
      final commands = _commands(ctx);
      expect(commands, isNot(contains(MediaSessionCommand.nextChapter)));
      expect(commands, isNot(contains(MediaSessionCommand.previousChapter)));
      // Moving to a headset turns them on, back to the speaker off again.
      _setRoute(ctx, _buds);
      expect(_commands(ctx), contains(MediaSessionCommand.nextChapter));
      _setRoute(ctx, OutputRoute.phoneSpeaker);
      expect(_commands(ctx), isNot(contains(MediaSessionCommand.nextChapter)));
      _expectSkipButtons(ctx);
    })
    ..when('the user drags the scrubber to 20:00', (ctx, args) async {
      await _ios(
        ctx,
      ).handle(MediaSessionCommand.seek, position: const Duration(minutes: 20));
      await pumpEventQueue();
    })
    ..then('playback seeks to 20:00', (ctx, args) {
      final world = _m(ctx).playback;
      expect(world.state.position, const Duration(minutes: 20));
      expect(_port(ctx).state!.position, const Duration(minutes: 20));
    })
    ..given('the user pauses from the lock screen', (ctx, args) async {
      final world = _m(ctx).playback..ensureBook();
      await playBookAt(world, const Duration(minutes: 5));
      final controller = _ios(ctx);
      await controller.handle(MediaSessionCommand.pause);
      await pumpEventQueue();
      expect(world.state.status, PlaybackStatus.paused);
    })
    ..when('the screen stays locked', (ctx, args) async {
      final world = _m(ctx).playback;
      await world.engine.onAppPaused();
      await world.advance(const Duration(minutes: 1));
    })
    ..then('the card remains and play resumes playback', (ctx, args) async {
      final world = _m(ctx).playback;
      final state = _port(ctx).state!;
      expect(state.visible, isTrue);
      expect(state.playing, isFalse);
      expect(state.commands, contains(MediaSessionCommand.play));
      await _ios(ctx).handle(MediaSessionCommand.play);
      await pumpEventQueue();
      expect(world.state.status, PlaybackStatus.playing);
      expect(_port(ctx).state!.playing, isTrue);
    });
}
