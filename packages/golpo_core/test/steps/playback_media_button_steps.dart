/// Real steps for the headset and Bluetooth button scenarios (PLY-205): a
/// [MediaButtonController] on the scenario's real engine and media session.
/// The press window is crossed with the scenario's fake clock.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'playback_media_session_steps.dart';
import 'playback_world.dart';
import 'registry.dart';

/// The buttons of one scenario.
MediaButtonController _buttons(ScenarioContext ctx) {
  final existing = ctx.state['mediaButtons'] as MediaButtonController?;
  if (existing != null) return existing;
  final world = PlaybackWorld.of(ctx);
  final buttons = MediaButtonController(
    controller: MediaSessionWorld.of(ctx).controller(),
    clock: world.clock,
    openLastPlayed: () async {
      final id = await world.store.lastPlayedBookId();
      if (id == null) return;
      await world.engine.load(id);
      await world.engine.play();
    },
  );
  ctx.state['mediaButtons'] = buttons;
  return buttons;
}

/// Presses [event] and lets the press window pass.
Future<void> _press(ScenarioContext ctx, MediaButtonEvent event) async {
  final world = PlaybackWorld.of(ctx);
  final done = _buttons(ctx).press(event);
  await world.advance(const Duration(milliseconds: 400));
  await done;
  await pumpEventQueue();
}

/// Ten-minute chapters in one 30-minute file.
void _defineChapters(PlaybackWorld world) {
  const chapter = Duration(minutes: 10);
  world.defineBook(
    [chapter * 3],
    chapters: [
      for (var i = 0; i < 3; i++)
        PlayableChapter(
          index: i,
          title: 'Chapter ${i + 1}',
          start: chapter * i,
          end: chapter * (i + 1),
        ),
    ],
  );
}

/// Registers the PLY-205 steps.
void registerPlaybackMediaButtonSteps(StepRegistry registry) {
  registry
    ..given('a book is playing and a headset is connected', (ctx, args) async {
      final world = PlaybackWorld.of(ctx);
      await world.play();
      expect(world.state.status, PlaybackStatus.playing);
    })
    ..when('the user presses the headset button once', (ctx, args) {
      return _press(ctx, MediaButtonEvent.hook);
    })
    ..given('a Bluetooth remote with a next button', (ctx, args) async {
      final world = PlaybackWorld.of(ctx);
      _defineChapters(world);
      await world.play();
      expect(world.state.chapterIndex, 0);
    })
    ..when('the user presses next', (ctx, args) {
      return _press(ctx, MediaButtonEvent.next);
    })
    ..then('playback moves to the next chapter', (ctx, args) {
      final world = PlaybackWorld.of(ctx);
      expect(world.state.chapterIndex, 1);
      expect(world.state.status, PlaybackStatus.playing);
    })
    ..given('no book has ever played', (ctx, args) async {
      final world = PlaybackWorld.of(ctx)..ensureBook();
      expect(world.state.status, PlaybackStatus.idle);
      expect(await world.store.lastPlayedBookId(), isNull);
    })
    ..when('a play button is pressed on a headset', (ctx, args) {
      return _press(ctx, MediaButtonEvent.play);
    })
    ..then(
      'the most recently listened book starts, or nothing happens when there is none',
      (ctx, args) async {
        final world = PlaybackWorld.of(ctx);
        final last = await world.store.lastPlayedBookId();
        if (last == null) {
          expect(world.state.status, PlaybackStatus.idle);
          expect(world.backend.status.isSounding, isFalse);
        } else {
          expect(world.state.book?.id, last);
          expect(world.state.status, PlaybackStatus.playing);
        }
      },
    );
}
