/// Real steps for what Golpo publishes to the platform media session
/// (PLY-203): a [MediaSessionController] on the scenario's real engine,
/// publishing to a [FakeMediaSessionPort] that models the platform (the
/// Android foreground service runs while the published state is playing;
/// the notification or card shows while it is not idle).
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

import 'playback_world.dart';
import 'registry.dart';

/// The default Golpo artwork in these scenarios.
final Uri defaultArtwork = Uri.file('/app/support/media/default_artwork.png');

/// The media sessions of one scenario (one per platform), on the
/// scenario's [PlaybackWorld] engine.
final class MediaSessionWorld {
  MediaSessionWorld._(this.playback);

  /// The world of [ctx].
  static MediaSessionWorld of(ScenarioContext ctx) =>
      (ctx.state['mediaSessionWorld'] ??= MediaSessionWorld._(
            PlaybackWorld.of(ctx),
          ))
          as MediaSessionWorld;

  /// The engine world.
  final PlaybackWorld playback;

  final Map<
    MediaSessionPlatform,
    (MediaSessionController, FakeMediaSessionPort)
  >
  _sessions = {};

  /// The platform the scenario talks about when it names none.
  MediaSessionPlatform platform = MediaSessionPlatform.android;

  /// Something to compare with later.
  Object? remembered;

  /// Whether the Android overflow offers Add bookmark (PLY-211 scenarios;
  /// set before the first session is used).
  bool bookmarks = false;

  /// The output route the session is told about (set before the first
  /// session is used; change it later through the controller).
  OutputRoute? route;

  /// The bookmark store behind Add bookmark.
  final FakeBookmarkStore bookmarkStore = FakeBookmarkStore([
    PlaybackWorld.bookId,
  ]);

  /// The bookmark service the notification's Add bookmark uses.
  late final BookmarkService bookmarkService = BookmarkService(
    bookmarkStore,
    clock: playback.clock,
  );

  /// The session for [on] (default [platform]), started on first use.
  MediaSessionController controller([MediaSessionPlatform? on]) =>
      _session(on).$1;

  /// The fake platform of [on] (default [platform]).
  FakeMediaSessionPort port([MediaSessionPlatform? on]) => _session(on).$2;

  (MediaSessionController, FakeMediaSessionPort) _session(
    MediaSessionPlatform? on,
  ) => _sessions.putIfAbsent(on ?? platform, () {
    final port = FakeMediaSessionPort();
    final controller = MediaSessionController(
      engine: playback.engine,
      port: port,
      clock: playback.clock,
      options: MediaSessionOptions(
        platform: on ?? platform,
        bookmarks: bookmarks,
      ),
      defaultArtwork: defaultArtwork,
      bookmarkAdder: bookmarkService.add,
    );
    final initial = route;
    if (initial != null) controller.updateRoute(initial);
    controller.start();
    return (controller, port);
  });
}

MediaSessionWorld _m(ScenarioContext ctx) => MediaSessionWorld.of(ctx);

/// Ten-minute chapters.
const Duration _chapter = Duration(minutes: 10);

/// Defines "Dracula" by Bram Stoker: one 30-minute file with three chapters
/// of ten minutes, with the given cover.
Future<void> _defineDracula(PlaybackWorld world, {String? cover}) async {
  world.defineBook(
    [_chapter * 3],
    chapters: [
      for (var i = 0; i < 3; i++)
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
      author: 'Bram Stoker',
      coverLocation: cover,
      files: book.files,
      chapters: book.chapters,
    ),
  );
}

/// Defines "Dracula" (three ten-minute chapters) for steps of other files;
/// [cover] is its cover location.
Future<void> defineDraculaBook(PlaybackWorld world, {String? cover}) =>
    _defineDracula(world, cover: cover);

/// Loads the book, seeks to [at] and plays, for steps of other files.
Future<void> playBookAt(PlaybackWorld world, Duration at) => _playAt(world, at);

/// Loads the book, seeks to [at] and plays.
Future<void> _playAt(PlaybackWorld world, Duration at) async {
  await world.seek(at);
  await world.play();
  await world.advance(const Duration(seconds: 1));
  expect(world.state.status, PlaybackStatus.playing);
}

/// The app goes to the background (screen locked or another app opened):
/// the lifecycle hook saves the position; then [wait] passes.
Future<void> _toBackground(MediaSessionWorld m, Duration wait) async {
  final world = m.playback;
  m.controller();
  m.remembered = (world.state.position, m.port().states.length);
  await world.engine.onAppPaused();
  await world.advance(wait);
}

/// Playback went on for the whole background time and the session kept
/// the foreground service and the notification.
void _expectContinued(MediaSessionWorld m, Duration wait) {
  final world = m.playback;
  final (before, published) = m.remembered! as (Duration, int);
  expect(world.state.status, PlaybackStatus.playing);
  expect(world.backend.status.isSounding, isTrue);
  expect(world.state.position, before + wait);
  expect(m.port().foreground, isTrue, reason: 'foreground service');
  expect(m.port().notificationShown, isTrue);
  // Nothing paused it on the way: every state published meanwhile plays.
  for (final s in m.port().states.skip(published)) {
    expect(s.playing, isTrue, reason: '$s');
  }
  // The background save happened (durable position near where it was).
  final saved = world.store.durablePositions[PlaybackWorld.bookId];
  expect(saved, isNotNull);
  expect(saved, greaterThanOrEqualTo(before.inMilliseconds));
}

/// Registers the PLY-203 media session steps.
void registerPlaybackMediaSessionSteps(StepRegistry registry) {
  registry
    // Background playback.
    ..when(
      'the user locks the device',
      (ctx, args) => _toBackground(_m(ctx), const Duration(minutes: 2)),
    )
    ..then(
      'audio continues without interruption',
      (ctx, args) => _expectContinued(_m(ctx), const Duration(minutes: 2)),
    )
    ..when(
      'the user opens another app that does not take audio focus',
      (ctx, args) => _toBackground(_m(ctx), const Duration(minutes: 1)),
    )
    ..then(
      'audio continues',
      (ctx, args) => _expectContinued(_m(ctx), const Duration(minutes: 1)),
    )
    ..given('a book is playing on Android', (ctx, args) async {
      final m = _m(ctx)..platform = MediaSessionPlatform.android;
      m.playback.ensureBook();
      await _playAt(m.playback, const Duration(minutes: 1));
      m.controller();
      expect(m.port().foreground, isTrue);
    })
    ..when('the app is swiped from recents', (ctx, args) async {
      final m = _m(ctx);
      final before = m.playback.state.position;
      final outcome = await m.controller().onTaskRemoved();
      expect(outcome, TaskRemovedOutcome.keptPlaying);
      m.remembered = (before, m.port().states.length);
      await m.playback.advance(const Duration(minutes: 1));
    })
    ..then(
      'playback continues and the media notification remains',
      (ctx, args) => _expectContinued(_m(ctx), const Duration(minutes: 1)),
    )
    // System media controls.
    ..given('a book with cover art is playing', (ctx, args) async {
      final world = _m(ctx).playback;
      await _defineDracula(world, cover: '/library/Covers/dracula.jpg');
      await _playAt(world, const Duration(minutes: 2));
    })
    ..when('the lock screen is opened', (ctx, args) {
      final m = _m(ctx);
      for (final p in MediaSessionPlatform.values) {
        m.controller(p);
      }
    })
    ..then('it shows title, author, chapter, cover and a scrubber', (
      ctx,
      args,
    ) {
      final m = _m(ctx);
      for (final p in MediaSessionPlatform.values) {
        final item = m.port(p).item!;
        final state = m.port(p).state!;
        expect(item.title, 'Dracula', reason: p.name);
        expect(item.artist, 'Bram Stoker', reason: p.name);
        expect(item.album, 'Chapter 1', reason: p.name);
        expect(item.artwork, Uri.file('/library/Covers/dracula.jpg'));
        // The scrubber: a length, a position on it and the seek command.
        expect(item.duration, _chapter);
        expect(state.position, m.playback.state.positionInChapter);
        expect(state.commands, contains(MediaSessionCommand.seek));
        expect(state.playing, isTrue);
      }
    })
    ..given('skip forward is set to 30 seconds', (ctx, args) async {
      final world = _m(ctx).playback..ensureBook();
      await world.engine.setSkipForwardInterval(const Duration(seconds: 30));
    })
    ..when('the user taps skip forward on the lock screen', (ctx, args) async {
      final m = _m(ctx)..platform = MediaSessionPlatform.ios;
      await m.playback.seek(const Duration(minutes: 10));
      m.remembered = m.playback.state.position;
      await m.controller().handle(MediaSessionCommand.fastForward);
    })
    ..then('the position advances 30 seconds', (ctx, args) {
      final m = _m(ctx);
      final after = (m.remembered! as Duration) + const Duration(seconds: 30);
      expect(m.playback.state.position, after);
      expect(m.port().state!.position, after);
      expect(
        m.port().state!.control(MediaSessionCommand.fastForward)!.label,
        'Skip forward 30 seconds',
      );
    })
    ..given('the user changed skip back to 20 seconds in settings', (
      ctx,
      args,
    ) async {
      final world = _m(ctx).playback..ensureBook();
      await world.engine.setSkipBackInterval(const Duration(seconds: 20));
    })
    ..when('the user taps skip back on the media controls', (ctx, args) async {
      final m = _m(ctx);
      await m.playback.seek(const Duration(minutes: 10));
      m.remembered = m.playback.state.position;
      await m.controller().handle(MediaSessionCommand.rewind);
    })
    ..then('the position moves back 20 seconds and the control label says 20', (
      ctx,
      args,
    ) {
      final m = _m(ctx);
      final after = (m.remembered! as Duration) - const Duration(seconds: 20);
      expect(m.playback.state.position, after);
      expect(m.port().state!.position, after);
      final label = m.port().state!.control(MediaSessionCommand.rewind)!.label;
      expect(label, 'Skip back 20 seconds');
    })
    ..given('a book with no cover', (ctx, args) async {
      final world = _m(ctx).playback;
      await _defineDracula(world);
    })
    ..when('the media controls are shown', (ctx, args) async {
      final m = _m(ctx);
      await _playAt(m.playback, Duration.zero);
      m.controller();
    })
    ..then('a default Golpo artwork is used', (ctx, args) {
      final item = _m(ctx).port().item!;
      expect(item.title, 'Dracula');
      expect(item.artwork, defaultArtwork);
    })
    ..given('playback crosses into the next chapter', (ctx, args) async {
      final m = _m(ctx);
      await _defineDracula(m.playback, cover: '/library/Covers/dracula.jpg');
      await _playAt(m.playback, _chapter - const Duration(seconds: 4));
      m.controller();
      expect(m.port().item!.album, 'Chapter 1');
      m.remembered = m.port().items.length;
    })
    ..when('the chapter changes', (ctx, args) async {
      final world = _m(ctx).playback;
      await world.advance(const Duration(seconds: 5));
      expect(world.state.chapterIndex, 1);
    })
    ..then('the media controls update the chapter title and times', (
      ctx,
      args,
    ) {
      final m = _m(ctx);
      final world = m.playback;
      final item = m.port().item!;
      expect(m.port().items.length, (m.remembered! as int) + 1);
      expect(item.album, 'Chapter 2');
      expect(item.chapterIndex, 1);
      expect(item.duration, _chapter);
      // The scrubber restarted at the chapter start: what the platform shows
      // now matches the position in the new chapter.
      final shown = m.port().state!.positionAt(world.clock.now());
      final diff = (shown - world.state.positionInChapter).abs();
      expect(diff, lessThanOrEqualTo(const Duration(seconds: 1)));
      expect(world.state.positionInChapter, lessThan(_chapter));
    })
    // Unsupported surfaces.
    ..when('the app is connected to a car head unit', (ctx, args) async {
      final m = _m(ctx)..platform = MediaSessionPlatform.android;
      m.playback.ensureBook();
      await _playAt(m.playback, const Duration(minutes: 1));
      final before = m.port().state!;
      m.remembered = before;
      // The car connects as a Bluetooth output: the engine is not told, and
      // the session has nothing car-specific to offer.
      m.controller().refresh();
      await m.playback.advance(const Duration(seconds: 2));
    })
    ..then('it behaves as an ordinary Bluetooth audio source', (ctx, args) {
      final m = _m(ctx);
      final before = m.remembered! as MediaSessionState;
      final now = m.port().state!;
      expect(m.playback.state.status, PlaybackStatus.playing);
      expect(m.controller().browsableItems, isEmpty);
      expect(now.controls, before.controls);
      expect(now.overflow, isEmpty);
      expect(m.port().items.map((i) => i.id).toSet(), {PlaybackWorld.bookId});
    });
}
