/// Real steps for the Android media notification (PLY-211): what the
/// session publishes (content line, cover, output, seek bar, the five
/// actions and the overflow), Add bookmark and the chapter actions, on a
/// [MediaSessionController] over the scenario's real engine. What Android
/// draws from those values is a device matter (docs/first-device-test.md).
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'playback_media_session_steps.dart';
import 'playback_world.dart';
import 'registry.dart';

const Duration _chapter = Duration(minutes: 10);
const String _cover = '/library/Covers/dracula.jpg';

MediaSessionWorld _m(ScenarioContext ctx) => MediaSessionWorld.of(ctx);

/// Defines "Dracula" by [author] with [chapters] chapters of ten minutes and
/// a cover.
Future<void> _defineBook(
  PlaybackWorld world, {
  required String author,
  required int chapters,
}) async {
  world.defineBook(
    [_chapter * chapters],
    chapters: [
      for (var i = 0; i < chapters; i++)
        PlayableChapter(
          index: i,
          title: 'Chapter ${i + 1}',
          start: _chapter * i,
          end: _chapter * (i + 1),
        ),
    ],
  );
  final book = await world.source.open(PlaybackWorld.bookId);
  world.source.add(
    PlayableBook(
      id: book.id,
      title: 'Dracula',
      author: author,
      coverLocation: _cover,
      files: book.files,
      chapters: book.chapters,
    ),
  );
}

/// Plays [chapter] (1-based) of the book, [into] after its start, with the
/// Android notification offering Add bookmark.
Future<MediaSessionWorld> _playInChapter(
  ScenarioContext ctx,
  int chapter, {
  Duration into = const Duration(minutes: 1),
}) async {
  final m = _m(ctx)
    ..platform = MediaSessionPlatform.android
    ..bookmarks = true;
  await m.playback.seek(_chapter * (chapter - 1) + into);
  await m.playback.play();
  expect(m.playback.state.status, PlaybackStatus.playing);
  m.controller();
  return m;
}

List<MediaSessionCommand> _commands(List<MediaSessionControl> controls) => [
  for (final c in controls) c.command,
];

/// Registers the PLY-211 steps.
void registerPlaybackMediaNotificationSteps(StepRegistry registry) {
  registry
    // Content and actions.
    ..given(
      'chapter 3 of a book by {string} plays on a Bluetooth device {string}',
      (ctx, args) async {
        final m = _m(ctx);
        await _defineBook(m.playback, author: args[0]! as String, chapters: 5);
        m.route = OutputRoute(
          kind: OutputKind.bluetooth,
          name: args[1]! as String,
        );
        await _playInChapter(ctx, 3);
      },
    )
    ..when('the media notification is expanded', (ctx, args) {
      // Expanding is the platform's: the session has published everything
      // the expanded view shows already.
      expect(_m(ctx).port().notificationShown, isTrue);
    })
    ..then(
      'it shows the title, {string}, the cover, the Bluetooth icon described '
      'as {string}, a seek bar and the five actions',
      (ctx, args) {
        final m = _m(ctx);
        final item = m.port().item!;
        final state = m.port().state!;
        expect(item.title, 'Dracula');
        expect(item.subtitle, args[0]);
        expect(item.artwork, Uri.file(_cover));
        expect(item.output?.kind, OutputKind.bluetooth);
        expect(item.output?.description, args[1]);
        expect(item.output?.label, 'Output: Buds, Bluetooth');
        // The seek bar: the chapter's length, a position on it, the seek
        // command.
        expect(item.duration, _chapter);
        expect(state.position, m.playback.state.positionInChapter);
        expect(state.commands, contains(MediaSessionCommand.seek));
        // The five actions in order, labelled with the default intervals.
        expect(_commands(state.controls), [
          MediaSessionCommand.previousChapter,
          MediaSessionCommand.rewind,
          MediaSessionCommand.pause,
          MediaSessionCommand.fastForward,
          MediaSessionCommand.nextChapter,
        ]);
        expect(
          [for (final c in state.controls) c.label],
          [
            'Previous chapter',
            'Skip back 15 seconds',
            'Pause',
            'Skip forward 30 seconds',
            'Next chapter',
          ],
        );
        expect(state.controls, hasLength(androidMaxControls));
        expect(state.compactIndices, [1, 2, 3]);
        expect(state.overflow.map((c) => c.label), ['Add bookmark']);
      },
    )
    // Add bookmark.
    ..given('a book is playing at 12:30', (ctx, args) async {
      final m = _m(ctx)
        ..platform = MediaSessionPlatform.android
        ..bookmarks = true;
      m.playback.ensureBook();
      await m.playback.seek(parseClock('12:30'));
      await m.playback.play();
      expect(m.playback.state.status, PlaybackStatus.playing);
      expect(m.playback.state.position, parseClock('12:30'));
      m.controller();
    })
    ..when('the user taps {string} in the notification overflow', (
      ctx,
      args,
    ) async {
      final m = _m(ctx);
      final control = m.port().state!.overflow.singleWhere(
        (c) => c.label == args[0],
      );
      await m.controller().handle(control.command);
    })
    ..then('a bookmark is created at 12:30 and playback continues', (
      ctx,
      args,
    ) async {
      final m = _m(ctx);
      final saved = await m.bookmarkService.list(PlaybackWorld.bookId);
      expect(saved, hasLength(1));
      expect(saved.single.positionMs, parseClock('12:30').inMilliseconds);
      expect(saved.single.kind, BookmarkKind.manual);
      expect(m.playback.state.status, PlaybackStatus.playing);
      expect(m.playback.backend.status.isSounding, isTrue);
      // The control confirms it for a moment, then reads "Add bookmark".
      expect(m.port().state!.overflow.single.label, 'Bookmark added');
      await m.playback.advance(bookmarkFeedbackDuration);
      expect(m.port().state!.overflow.single.label, 'Add bookmark');
    })
    // Chapter actions.
    ..when('the user taps next chapter in the notification', (ctx, args) async {
      final m = _m(ctx)
        ..platform = MediaSessionPlatform.android
        ..bookmarks = true;
      m.controller();
      expect(
        m.port().state!.commands,
        contains(MediaSessionCommand.nextChapter),
      );
      await m.controller().handle(MediaSessionCommand.nextChapter);
      await m.playback.advance(const Duration(seconds: 1));
    })
    ..then('playback moves to chapter 4 and the line reads {string}', (
      ctx,
      args,
    ) {
      final m = _m(ctx);
      expect(m.playback.state.chapterIndex, 3);
      expect(m.port().item!.subtitle, args[0]);
      expect(m.port().item!.subtitle, 'Chapter 4 · Author');
    })
    // First and last chapter.
    ..given('playback is in the last chapter', (ctx, args) async {
      final m = _m(ctx);
      await _defineBook(m.playback, author: 'Author', chapters: 4);
      await _playInChapter(ctx, 4);
    })
    ..when('the notification is shown', (ctx, args) {
      expect(_m(ctx).port().notificationShown, isTrue);
    })
    ..then('the next chapter action is disabled', (ctx, args) {
      final state = _m(ctx).port().state!;
      final next = state.control(MediaSessionCommand.nextChapter);
      expect(next, isNotNull);
      expect(next!.enabled, isFalse);
      expect(state.commands, isNot(contains(MediaSessionCommand.nextChapter)));
      // Previous, rewind, play or pause and forward stay.
      expect(
        state.commands,
        containsAll([
          MediaSessionCommand.previousChapter,
          MediaSessionCommand.rewind,
          MediaSessionCommand.pause,
          MediaSessionCommand.fastForward,
        ]),
      );
    })
    // Route changes.
    ..given('the notification shows the Bluetooth icon for {string}', (
      ctx,
      args,
    ) async {
      final m = _m(ctx);
      await _defineBook(m.playback, author: 'Author', chapters: 3);
      m.route = OutputRoute(
        kind: OutputKind.bluetooth,
        name: args[0]! as String,
      );
      await _playInChapter(ctx, 1);
      final output = m.port().item!.output;
      expect(output?.kind, OutputKind.bluetooth);
      expect(output?.description, args[0]);
    })
    ..when('audio moves to the phone speaker', (ctx, args) {
      _m(ctx).controller().updateRoute(OutputRoute.phoneSpeaker);
    })
    ..then('the notification shows the phone icon', (ctx, args) {
      final m = _m(ctx);
      final output = m.port().item!.output;
      expect(output?.kind, OutputKind.phoneSpeaker);
      expect(output?.description, 'Phone');
      // Nothing else of the notification changed with the route.
      expect(m.port().item!.subtitle, 'Chapter 1 · Author');
      expect(m.port().state!.playing, isTrue);
    });
}
