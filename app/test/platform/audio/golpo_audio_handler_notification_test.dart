// The Android media notification (PLY-211): what the handler publishes as
// content (title, "Chapter N · Author", cover, output, seek bar), the five
// actions with the Add bookmark custom action behind them, and what that
// action does with and without an attached engine. The mapping rules
// themselves are tested in golpo_core (media_session_test.dart); the engine
// is the real one on the core fakes, the bookmark store the core's fake.
import 'package:audio_service/audio_service.dart' as svc;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/audio/golpo_audio_handler.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

Duration _m(int m) => Duration(minutes: m);

const _book = 'dracula';
const _cover = '/storage/Covers/dracula.jpg';
final _default = Uri.file('/support/media/default_artwork_v1.png');
const _buds = OutputRoute(kind: OutputKind.bluetooth, name: 'Buds');

PlayableBook _dracula({int chapters = 3, String? author = 'Bram Stoker'}) =>
    PlayableBook(
      id: _book,
      title: 'Dracula',
      author: author,
      coverLocation: _cover,
      files: [
        PlayableFile(
          index: 0,
          location: '/books/$_book/1.mp3',
          duration: _m(10 * chapters),
        ),
      ],
      chapters: chapters < 2
          ? const []
          : [
              for (var i = 0; i < chapters; i++)
                PlayableChapter(
                  index: i,
                  title: 'Part ${i + 1}',
                  start: _m(10 * i),
                  end: _m(10 * (i + 1)),
                ),
            ],
    );

final class _Rig {
  _Rig({
    MediaSessionPlatform platform = MediaSessionPlatform.android,
    int chapters = 3,
    String? author = 'Bram Stoker',
  }) {
    source.add(_dracula(chapters: chapters, author: author));
    backend = FakeAudioBackend(
      clock,
      durations: {'/books/$_book/1.mp3': _m(10 * chapters)},
    );
    engine = PlaybackEngine(
      backend: backend,
      store: FakePlaybackStore(clock, {
        _book: _m(10 * chapters).inMilliseconds,
      }),
      source: source,
      clock: clock,
    );
    handler = GolpoAudioHandler(
      platform: platform,
      defaultArtwork: _default,
      clock: clock,
      coverExists: (path) => path == _cover,
      bookmarks: true,
    );
  }

  final clock = FakeClock();
  final source = FakeBookSource();
  final bookmarkStore = FakeBookmarkStore([_book]);
  late final bookmarkService = BookmarkService(bookmarkStore, clock: clock);
  late final FakeAudioBackend backend;
  late final PlaybackEngine engine;
  late final GolpoAudioHandler handler;

  svc.PlaybackState get state => handler.playbackState.value;
  svc.MediaItem get item => handler.mediaItem.value!;

  /// Attached, wired like the app's `mediaSessionProvider`, the book loaded
  /// and playing at [at].
  Future<void> playing({Duration at = Duration.zero}) async {
    handler.addBookmark = bookmarkService.add;
    await handler.attach(engine);
    await engine.load(_book);
    await engine.seek(at);
    await engine.play();
    await pumpEventQueue();
  }

  Future<List<Bookmark>> bookmarks() => bookmarkStore.list(_book);

  Future<void> dispose() async {
    await handler.detach();
    await engine.dispose();
  }
}

String? _custom(svc.MediaControl c) => c.customAction?.name;

void main() {
  late _Rig rig;
  tearDown(() => rig.dispose());

  group('content', () {
    test('title, the chapter and author line, cover, seek bar', () async {
      rig = _Rig();
      await rig.playing(at: _m(20) + const Duration(seconds: 30));
      final item = rig.item;
      expect(item.title, 'Dracula');
      expect(item.displayTitle, 'Dracula');
      expect(item.displaySubtitle, 'Chapter 3 · Bram Stoker');
      expect(item.artist, 'Bram Stoker');
      expect(item.album, 'Part 3');
      expect(item.artUri, Uri.file(_cover));
      // The seek bar covers the chapter; the position is on it.
      expect(item.duration, _m(10));
      expect(rig.state.updatePosition, const Duration(seconds: 30));
      expect(rig.state.systemActions, contains(svc.MediaAction.seek));
    });

    test('the line follows a chapter change', () async {
      rig = _Rig();
      await rig.playing(at: _m(10));
      expect(rig.item.displaySubtitle, 'Chapter 2 · Bram Stoker');
      await rig.engine.nextChapter();
      await pumpEventQueue();
      expect(rig.item.displaySubtitle, 'Chapter 3 · Bram Stoker');
    });

    test('a book without chapters shows the author alone, whole-book '
        'seek bar', () async {
      rig = _Rig(chapters: 1);
      await rig.playing();
      expect(rig.item.displaySubtitle, 'Bram Stoker');
      expect(rig.item.duration, _m(10));
    });

    test('a book without an author shows the chapter alone', () async {
      rig = _Rig(author: null);
      await rig.playing();
      expect(rig.item.displaySubtitle, 'Chapter 1');
    });

    test('the default artwork stands in for a missing cover', () async {
      rig = _Rig();
      rig.source.add(
        PlayableBook(
          id: _book,
          title: 'Dracula',
          files: _dracula().files,
          chapters: _dracula().chapters,
        ),
      );
      await rig.playing();
      expect(rig.item.artUri, _default);
    });
  });

  group('output route', () {
    test('is published with the item: description and kind', () async {
      rig = _Rig();
      rig.handler.updateRoute(_buds);
      await rig.playing();
      expect(rig.item.displayDescription, 'Output: Buds, Bluetooth');
      expect(rig.item.extras, containsPair('outputKind', 'bluetooth'));
      expect(rig.item.extras, containsPair('outputDescription', 'Buds'));
    });

    test('a route change republishes the item', () async {
      rig = _Rig();
      await rig.playing();
      final before = <svc.MediaItem?>[];
      final sub = rig.handler.mediaItem.listen(before.add);
      rig.handler.updateRoute(_buds);
      await pumpEventQueue();
      expect(rig.item.extras, containsPair('outputKind', 'bluetooth'));
      rig.handler.updateRoute(OutputRoute.phoneSpeaker);
      await pumpEventQueue();
      expect(rig.item.extras, containsPair('outputKind', 'phoneSpeaker'));
      expect(rig.item.extras, containsPair('outputDescription', 'Phone'));
      expect(rig.item.displayDescription, 'Output: Phone');
      await sub.cancel();
    });

    test('iOS has no output description', () async {
      rig = _Rig(platform: MediaSessionPlatform.ios);
      rig.handler.updateRoute(_buds);
      await rig.playing();
      expect(rig.item.displayDescription, isNull);
      expect(rig.item.extras, isNot(contains('outputKind')));
    });
  });

  group('actions', () {
    test('five actions in order, Add bookmark after them as a custom '
        'action', () async {
      rig = _Rig();
      await rig.playing(at: _m(10));
      final controls = rig.state.controls;
      expect(
        [for (final c in controls) c.label],
        [
          'Previous chapter',
          'Skip back 15 seconds',
          'Pause',
          'Skip forward 30 seconds',
          'Next chapter',
          'Add bookmark',
        ],
      );
      expect(
        [for (final c in controls.take(5)) c.action],
        [
          svc.MediaAction.skipToPrevious,
          svc.MediaAction.rewind,
          svc.MediaAction.pause,
          svc.MediaAction.fastForward,
          svc.MediaAction.skipToNext,
        ],
      );
      final bookmark = controls.last;
      expect(bookmark.action, svc.MediaAction.custom);
      expect(_custom(bookmark), addBookmarkActionName);
      expect(bookmark.androidIcon, addBookmarkIcon);
      // Compact view: rewind, play or pause, forward.
      expect(rig.state.androidCompactActionIndices, [1, 2, 3]);
    });

    test('labels follow the intervals when they change', () async {
      rig = _Rig();
      await rig.playing(at: _m(10));
      await rig.engine.setSkipBackInterval(const Duration(seconds: 20));
      await rig.engine.setSkipForwardInterval(const Duration(seconds: 45));
      await pumpEventQueue();
      expect(rig.state.controls[1].label, 'Skip back 20 seconds');
      expect(rig.state.controls[3].label, 'Skip forward 45 seconds');
    });

    test('paused shows Play', () async {
      rig = _Rig();
      await rig.playing(at: _m(10));
      await rig.engine.pause();
      await pumpEventQueue();
      expect(rig.state.controls[2].label, 'Play');
      expect(rig.state.controls[2].action, svc.MediaAction.play);
      expect(rig.state.playing, isFalse);
    });

    test(
      'first chapter keeps previous; last chapter leaves next out',
      () async {
        rig = _Rig();
        await rig.playing();
        expect(rig.state.controls.first.action, svc.MediaAction.skipToPrevious);
        await rig.engine.seek(_m(25));
        await pumpEventQueue();
        final actions = [for (final c in rig.state.controls) c.action];
        expect(actions, isNot(contains(svc.MediaAction.skipToNext)));
        expect(actions.last, svc.MediaAction.custom);
        expect(rig.state.androidCompactActionIndices, [1, 2, 3]);
      },
    );

    test('a book without chapters has no chapter buttons', () async {
      rig = _Rig(chapters: 1);
      await rig.playing();
      expect(
        [for (final c in rig.state.controls) c.action],
        [
          svc.MediaAction.rewind,
          svc.MediaAction.pause,
          svc.MediaAction.fastForward,
          svc.MediaAction.custom,
        ],
      );
      expect(rig.state.androidCompactActionIndices, [0, 1, 2]);
    });

    test('iOS never gets the overflow action', () async {
      rig = _Rig(platform: MediaSessionPlatform.ios);
      await rig.playing(at: _m(10));
      expect([
        for (final c in rig.state.controls) c.action,
      ], isNot(contains(svc.MediaAction.custom)));
    });

    test('an error state still publishes (no crash, no seek)', () async {
      rig = _Rig();
      rig.backend.missingLocations.add('/books/$_book/1.mp3');
      rig.handler.addBookmark = rig.bookmarkService.add;
      await rig.handler.attach(rig.engine);
      await rig.engine.load(_book);
      await pumpEventQueue();
      expect(rig.state.processingState, svc.AudioProcessingState.error);
      expect(rig.state.errorMessage, isNotNull);
    });
  });

  group('Add bookmark', () {
    test('adds a manual bookmark at the current position of the loaded '
        'book and playback continues', () async {
      rig = _Rig();
      await rig.playing(at: _m(12) + const Duration(seconds: 30));
      await rig.handler.customAction(addBookmarkActionName);
      final saved = await rig.bookmarks();
      expect(saved, hasLength(1));
      expect(saved.single.bookId, _book);
      expect(
        saved.single.positionMs,
        (_m(12) + const Duration(seconds: 30)).inMilliseconds,
      );
      expect(saved.single.kind, BookmarkKind.manual);
      expect(rig.state.playing, isTrue);
      expect(rig.backend.status.isSounding, isTrue);
    });

    test('the control confirms for a few seconds, then reads Add bookmark '
        'again', () async {
      rig = _Rig();
      await rig.playing(at: _m(12));
      await rig.handler.customAction(addBookmarkActionName);
      await pumpEventQueue();
      expect(rig.state.controls.last.label, 'Bookmark added');
      expect(rig.state.controls.last.androidIcon, bookmarkAddedIcon);
      rig.clock.advance(bookmarkFeedbackDuration);
      await pumpEventQueue();
      expect(rig.state.controls.last.label, 'Add bookmark');
      expect(rig.state.controls.last.androidIcon, addBookmarkIcon);
    });

    test('a second press in the same second is not an error', () async {
      rig = _Rig();
      await rig.playing(at: _m(12));
      await rig.handler.customAction(addBookmarkActionName);
      await rig.handler.customAction(addBookmarkActionName);
      await pumpEventQueue();
      expect(await rig.bookmarks(), hasLength(1));
      expect(rig.state.controls.last.label, 'Bookmark already here');
      expect(rig.state.playing, isTrue);
    });

    test('with no book loaded it does nothing', () async {
      rig = _Rig();
      rig.handler.addBookmark = rig.bookmarkService.add;
      await rig.handler.attach(rig.engine);
      await rig.handler.customAction(addBookmarkActionName);
      expect(await rig.bookmarks(), isEmpty);
    });

    test('a failing store never throws into the platform', () async {
      rig = _Rig();
      await rig.playing(at: _m(12));
      rig.handler.addBookmark = (id, ms) => throw StateError('disk full');
      await expectLater(
        rig.handler.customAction(addBookmarkActionName),
        completes,
      );
      expect(rig.state.controls.last.label, 'Add bookmark');
      expect(rig.state.playing, isTrue);
    });

    test('a book that was deleted meanwhile is not an error', () async {
      rig = _Rig();
      await rig.playing(at: _m(12));
      rig.bookmarkStore.removeBook(_book);
      await expectLater(
        rig.handler.customAction(addBookmarkActionName),
        completes,
      );
      expect(rig.state.playing, isTrue);
    });

    test('without a bookmark service it does nothing', () async {
      rig = _Rig();
      await rig.playing(at: _m(12));
      rig.handler.addBookmark = null;
      await rig.handler.customAction(addBookmarkActionName);
      expect(await rig.bookmarks(), isEmpty);
    });

    test('headless: pressed before the engine is attached, it waits and then '
        'bookmarks the restored book', () async {
      rig = _Rig();
      // The service started the process for the press: no engine yet.
      await rig.handler.customAction(addBookmarkActionName);
      expect(await rig.bookmarks(), isEmpty);
      // The restore loads the book at its saved position, then the
      // connector wires the handler, like mediaSessionProvider.
      await rig.handler.attach(rig.engine);
      await rig.engine.load(_book);
      await rig.engine.seek(_m(10) + const Duration(seconds: 5));
      rig.handler.addBookmark = rig.bookmarkService.add;
      await rig.handler.deliverPending();
      final saved = await rig.bookmarks();
      expect(saved, hasLength(1));
      expect(
        saved.single.positionMs,
        (_m(10) + const Duration(seconds: 5)).inMilliseconds,
      );
    });

    test('after the scope went away a press is ignored', () async {
      rig = _Rig();
      await rig.playing(at: _m(12));
      await rig.handler.detach();
      await rig.handler.customAction(addBookmarkActionName);
      expect(await rig.bookmarks(), isEmpty);
      // And it is not kept for a later attachment either.
      await rig.handler.attach(rig.engine);
      await rig.handler.deliverPending();
      expect(await rig.bookmarks(), isEmpty);
    });

    test('other custom actions are left to the base handler', () async {
      rig = _Rig();
      await rig.playing(at: _m(12));
      await expectLater(rig.handler.customAction('unknown'), completes);
      expect(await rig.bookmarks(), isEmpty);
    });
  });
}
