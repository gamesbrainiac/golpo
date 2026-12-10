// The Android media notification's values (PLY-211): the second line, the
// output, the five actions and the Add bookmark overflow with its feedback,
// for every variant of book, status, interval and route. What Android draws
// from them is a device matter; the app side is tested in
// app/test/platform/audio/golpo_audio_handler_notification_test.dart.
@Tags(['playback-background'])
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

Duration _s(int s) => Duration(seconds: s);
Duration _m(int m) => Duration(minutes: m);

const _bookId = 'book';
const _buds = OutputRoute(kind: OutputKind.bluetooth, name: 'Buds');

final class _Rig {
  _Rig({
    int chapters = 3,
    String? author = 'Bram Stoker',
    MediaSessionPlatform platform = MediaSessionPlatform.android,
    bool bookmarks = true,
    OutputRoute? route,
  }) {
    source.add(
      PlayableBook(
        id: _bookId,
        title: 'Dracula',
        author: author,
        files: [
          PlayableFile(
            index: 0,
            location: '/books/1.mp3',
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
      ),
    );
    engine = PlaybackEngine(
      backend: FakeAudioBackend(
        clock,
        durations: {'/books/1.mp3': _m(10 * chapters)},
      ),
      store: FakePlaybackStore(clock, {
        _bookId: _m(10 * chapters).inMilliseconds,
      }),
      source: source,
      clock: clock,
    );
    controller = MediaSessionController(
      engine: engine,
      port: port,
      clock: clock,
      options: MediaSessionOptions(platform: platform, bookmarks: bookmarks),
      bookmarkAdder: service.add,
    );
    if (route != null) controller.updateRoute(route);
    controller.start();
  }

  final clock = FakeClock();
  final source = FakeBookSource();
  final port = FakeMediaSessionPort();
  final store = FakeBookmarkStore([_bookId]);
  late final service = BookmarkService(store, clock: clock);
  late final PlaybackEngine engine;
  late final MediaSessionController controller;

  Future<void> play({Duration at = Duration.zero}) async {
    await engine.load(_bookId);
    await engine.seek(at);
    await engine.play();
    await pumpEventQueue();
  }

  List<String> get labels => [for (final c in port.state!.controls) c.label];
  List<MediaSessionCommand> get commands => [
    for (final c in port.state!.controls) c.command,
  ];
  String? get line => port.item?.subtitle;

  Future<void> dispose() async {
    await controller.dispose();
    await engine.dispose();
  }
}

void main() {
  late _Rig rig;
  tearDown(() => rig.dispose());

  group('the second line', () {
    test('Chapter N · Author with several chapters', () async {
      rig = _Rig();
      await rig.play(at: _m(20));
      expect(rig.line, 'Chapter 3 · Bram Stoker');
    });

    test('follows the chapter', () async {
      rig = _Rig();
      await rig.play();
      expect(rig.line, 'Chapter 1 · Bram Stoker');
      await rig.engine.nextChapter();
      await pumpEventQueue();
      expect(rig.line, 'Chapter 2 · Bram Stoker');
    });

    test('the number is the chapter position, not its title', () async {
      rig = _Rig();
      await rig.play(at: _m(10));
      expect(rig.port.item!.album, 'Part 2');
      expect(rig.line, 'Chapter 2 · Bram Stoker');
    });

    test('a book without chapters shows the author alone', () async {
      rig = _Rig(chapters: 1);
      await rig.play();
      expect(rig.line, 'Bram Stoker');
    });

    test('a book without an author shows the chapter alone', () async {
      rig = _Rig(author: null);
      await rig.play();
      expect(rig.line, 'Chapter 1');
    });

    test('a blank author counts as none', () async {
      rig = _Rig(author: '  ');
      await rig.play();
      expect(rig.line, 'Chapter 1');
    });

    test('no chapters and no author leave the line out', () async {
      rig = _Rig(chapters: 1, author: null);
      await rig.play();
      expect(rig.line, isNull);
    });
  });

  group('seek bar', () {
    test('covers the chapter with several chapters', () async {
      rig = _Rig();
      await rig.play(at: _m(20) + _s(30));
      expect(rig.port.item!.duration, _m(10));
      expect(rig.port.state!.position, _s(30));
      expect(rig.port.state!.commands, contains(MediaSessionCommand.seek));
    });

    test('covers the whole book without chapters', () async {
      rig = _Rig(chapters: 1);
      await rig.play(at: _m(4));
      expect(rig.port.item!.duration, _m(10));
      expect(rig.port.state!.position, _m(4));
      expect(rig.port.state!.commands, contains(MediaSessionCommand.seek));
    });
  });

  group('actions', () {
    test('many chapters: five in order, bookmark in the overflow', () async {
      rig = _Rig();
      await rig.play(at: _m(10));
      expect(rig.labels, [
        'Previous chapter',
        'Skip back 15 seconds',
        'Pause',
        'Skip forward 30 seconds',
        'Next chapter',
      ]);
      expect(rig.port.state!.controls, hasLength(androidMaxControls));
      expect(rig.port.state!.overflow.map((c) => c.label), ['Add bookmark']);
      expect(rig.port.state!.compactIndices, [1, 2, 3]);
    });

    test('first chapter: previous restarts the chapter, so it stays', () async {
      rig = _Rig();
      await rig.play();
      expect(rig.commands.first, MediaSessionCommand.previousChapter);
      expect(
        rig.port.state!.control(MediaSessionCommand.nextChapter)!.enabled,
        isTrue,
      );
    });

    test('last chapter: next is disabled and not a command', () async {
      rig = _Rig();
      await rig.play(at: _m(25));
      final next = rig.port.state!.control(MediaSessionCommand.nextChapter);
      expect(next!.enabled, isFalse);
      expect(
        rig.port.state!.commands,
        isNot(contains(MediaSessionCommand.nextChapter)),
      );
      expect(rig.port.state!.compactIndices, [1, 2, 3]);
    });

    test('one chapter: rewind, play or pause, forward only', () async {
      rig = _Rig(chapters: 1);
      await rig.play();
      expect(rig.commands, [
        MediaSessionCommand.rewind,
        MediaSessionCommand.pause,
        MediaSessionCommand.fastForward,
      ]);
      expect(rig.port.state!.compactIndices, [0, 1, 2]);
    });

    test('paused shows Play', () async {
      rig = _Rig();
      await rig.play(at: _m(10));
      await rig.engine.pause();
      await pumpEventQueue();
      expect(rig.labels[2], 'Play');
      expect(rig.port.state!.playing, isFalse);
    });

    test('changed intervals relabel the actions', () async {
      rig = _Rig();
      await rig.play(at: _m(10));
      await rig.engine.setSkipBackInterval(_s(20));
      await rig.engine.setSkipForwardInterval(_s(45));
      await pumpEventQueue();
      expect(rig.labels[1], 'Skip back 20 seconds');
      expect(rig.labels[3], 'Skip forward 45 seconds');
    });

    test('no bookmark option, no overflow', () async {
      rig = _Rig(bookmarks: false);
      await rig.play();
      expect(rig.port.state!.overflow, isEmpty);
    });

    test(
      'iOS: no overflow, no output, no chapter buttons by default',
      () async {
        rig = _Rig(platform: MediaSessionPlatform.ios, route: _buds);
        await rig.play(at: _m(10));
        expect(rig.port.state!.overflow, isEmpty);
        expect(rig.port.item!.output, isNull);
        expect(rig.commands, [
          MediaSessionCommand.rewind,
          MediaSessionCommand.pause,
          MediaSessionCommand.fastForward,
        ]);
      },
    );

    test('buffering shows Pause, an error shows Play', () {
      const options = MediaSessionOptions(
        platform: MediaSessionPlatform.android,
        bookmarks: true,
      );
      (List<MediaSessionControl>, List<MediaSessionControl>) controls(
        PlaybackStatus status,
      ) => mediaSessionControls(
        PlaybackState(status: status),
        options: options,
        skipBack: _s(15),
        skipForward: _s(30),
      );
      expect(controls(PlaybackStatus.buffering).$1[1].label, 'Pause');
      expect(controls(PlaybackStatus.error).$1[1].label, 'Play');
      expect(controls(PlaybackStatus.loading).$1[1].label, 'Play');
      expect(controls(PlaybackStatus.completed).$1[1].label, 'Play');
      expect(controls(PlaybackStatus.error).$2.single.label, 'Add bookmark');
    });
  });

  group('output', () {
    test('the kind and the device name are published with the item', () async {
      rig = _Rig(route: _buds);
      await rig.play();
      final output = rig.port.item!.output!;
      expect(output.kind, OutputKind.bluetooth);
      expect(output.description, 'Buds');
      expect(output.label, 'Output: Buds, Bluetooth');
    });

    test('a route change republishes the item with the new output', () async {
      rig = _Rig(route: _buds);
      await rig.play();
      final published = rig.port.items.length;
      rig.controller.updateRoute(OutputRoute.phoneSpeaker);
      expect(rig.port.items.length, published + 1);
      expect(rig.port.item!.output!.kind, OutputKind.phoneSpeaker);
      expect(rig.port.item!.output!.description, 'Phone');
      // The same route again publishes nothing.
      rig.controller.updateRoute(OutputRoute.phoneSpeaker);
      expect(rig.port.items.length, published + 1);
    });

    test('no output at all leaves it out; no name uses the kind', () {
      expect(MediaSessionOutput.of(OutputRoute.none), isNull);
      const car = OutputRoute(kind: OutputKind.car);
      expect(MediaSessionOutput.of(car)!.description, 'Car');
      expect(MediaSessionOutput.of(car)!.label, 'Output: Car');
      const same = OutputRoute(kind: OutputKind.bluetooth, name: 'Bluetooth');
      expect(MediaSessionOutput.of(same)!.label, 'Output: Bluetooth');
    });

    test('a route set before the book is loaded is used', () async {
      rig = _Rig();
      rig.controller.updateRoute(_buds);
      await rig.play();
      expect(rig.port.item!.output!.description, 'Buds');
    });
  });

  group('Add bookmark', () {
    test('adds at the engine position and confirms, then expires', () async {
      rig = _Rig();
      await rig.play(at: _m(12) + _s(30));
      await rig.controller.handle(MediaSessionCommand.addBookmark);
      final saved = await rig.store.list(_bookId);
      expect(saved.single.positionMs, (_m(12) + _s(30)).inMilliseconds);
      expect(rig.port.state!.overflow.single.label, 'Bookmark added');
      expect(rig.port.state!.overflow.single.feedback, BookmarkFeedback.added);
      rig.clock.advance(bookmarkFeedbackDuration);
      expect(rig.port.state!.overflow.single.label, 'Add bookmark');
      expect(rig.engine.state.isPlaying, isTrue);
    });

    test('a duplicate second says so and writes nothing', () async {
      rig = _Rig();
      await rig.play(at: _m(12));
      await rig.controller.handle(MediaSessionCommand.addBookmark);
      await rig.controller.handle(MediaSessionCommand.addBookmark);
      expect(await rig.store.list(_bookId), hasLength(1));
      expect(
        rig.port.state!.overflow.single.feedback,
        BookmarkFeedback.existing,
      );
    });

    test('a second press restarts the confirmation time', () async {
      rig = _Rig();
      await rig.play(at: _m(12));
      await rig.controller.handle(MediaSessionCommand.addBookmark);
      rig.clock.advance(_s(2));
      await rig.controller.handle(MediaSessionCommand.addBookmark);
      rig.clock.advance(_s(2));
      expect(
        rig.port.state!.overflow.single.feedback,
        isNot(BookmarkFeedback.none),
      );
      rig.clock.advance(_s(1));
      expect(rig.port.state!.overflow.single.feedback, BookmarkFeedback.none);
    });

    test(
      'does nothing without a book, an adder or when the store fails',
      () async {
        rig = _Rig();
        await rig.controller.handle(MediaSessionCommand.addBookmark);
        expect(await rig.store.list(_bookId), isEmpty);
        await rig.play(at: _m(5));
        rig.controller.bookmarkAdder = null;
        await rig.controller.handle(MediaSessionCommand.addBookmark);
        expect(await rig.store.list(_bookId), isEmpty);
        rig.controller.bookmarkAdder = (id, ms) => throw StateError('disk');
        await expectLater(
          rig.controller.handle(MediaSessionCommand.addBookmark),
          completes,
        );
        expect(rig.port.state!.overflow.single.feedback, BookmarkFeedback.none);
      },
    );

    test('a timer left over after dispose publishes nothing', () async {
      rig = _Rig();
      await rig.play(at: _m(5));
      await rig.controller.handle(MediaSessionCommand.addBookmark);
      final published = rig.port.states.length;
      await rig.controller.dispose();
      rig.clock.advance(bookmarkFeedbackDuration);
      expect(rig.port.states.length, published);
    });
  });
}
