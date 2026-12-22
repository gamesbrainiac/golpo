@Tags(['playback-background'])
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

Duration _s(int s) => Duration(seconds: s);
Duration _m(int m) => Duration(minutes: m);

const _chaptered = 'chaptered'; // one 30:00 file, chapters of 10:00
const _plain = 'plain'; // one 1:00:00 file, no chapters
const _broken = 'broken'; // two 10:00 files, the second missing

final _default = Uri.file('/support/default_artwork.png');

PlayableBook _book(
  String id, {
  int files = 1,
  Duration length = const Duration(hours: 1),
  List<PlayableChapter> chapters = const [],
  String? cover,
}) => PlayableBook(
  id: id,
  title: 'Title $id',
  author: 'Author $id',
  coverLocation: cover,
  files: [
    for (var i = 0; i < files; i++)
      PlayableFile(
        index: i,
        location: '/books/$id/${i + 1}.mp3',
        duration: length,
      ),
  ],
  chapters: chapters,
);

final class _Harness {
  _Harness({
    MediaSessionPlatform platform = MediaSessionPlatform.android,
    String? cover = '/covers/chaptered.jpg',
    bool Function(String)? coverExists,
    bool bookmarks = false,
  }) {
    source
      ..add(
        _book(
          _chaptered,
          length: _m(30),
          cover: cover,
          chapters: [
            for (var i = 0; i < 3; i++)
              PlayableChapter(
                index: i,
                title: 'Chapter ${i + 1}',
                start: _m(10 * i),
                end: _m(10 * (i + 1)),
              ),
          ],
        ),
      )
      ..add(_book(_plain))
      ..add(_book(_broken, files: 2, length: _m(10)));
    backend = FakeAudioBackend(
      clock,
      durations: {
        '/books/$_chaptered/1.mp3': _m(30),
        '/books/$_plain/1.mp3': const Duration(hours: 1),
      },
      missingLocations: {'/books/$_broken/2.mp3'},
    );
    engine = PlaybackEngine(
      backend: backend,
      store: FakePlaybackStore(clock, {
        _chaptered: _m(30).inMilliseconds,
        _plain: const Duration(hours: 1).inMilliseconds,
        _broken: _m(20).inMilliseconds,
      }),
      source: source,
      clock: clock,
      // Books here end without a next book starting (auto-play is off).
      settings: InMemoryPlaybackSettingsStore()..setAutoPlayNext(on: false),
    );
    controller = MediaSessionController(
      engine: engine,
      port: port,
      clock: clock,
      options: MediaSessionOptions(platform: platform, bookmarks: bookmarks),
      defaultArtwork: _default,
      coverExists: coverExists ?? (_) => true,
    );
  }

  final clock = FakeClock();
  final source = FakeBookSource();
  final port = FakeMediaSessionPort();
  late final FakeAudioBackend backend;
  late final PlaybackEngine engine;
  late final MediaSessionController controller;

  Future<void> load(String id, {Duration? at}) async {
    controller.start();
    await engine.load(id);
    if (at != null) await engine.seek(at);
    await pumpEventQueue();
  }

  Future<void> play(String id, {Duration at = Duration.zero}) async {
    await load(id, at: at);
    await engine.play();
    await pumpEventQueue();
  }

  Future<void> advance(Duration by) async {
    // Like the platform: time passes in small steps.
    final end = clock.now().add(by);
    while (clock.now().isBefore(end)) {
      final step = end.difference(clock.now());
      clock.advance(step < _s(1) ? step : _s(1));
      await pumpEventQueue(times: 2);
    }
  }

  List<MediaSessionCommand> get commands => [
    for (final c in port.state!.controls) c.command,
  ];

  Future<void> dispose() async {
    await controller.dispose();
    await engine.dispose();
  }
}

void main() {
  group('mapping', () {
    test('idle publishes the idle state and no item', () {
      final now = DateTime.utc(2026);
      const opts = MediaSessionOptions(platform: MediaSessionPlatform.android);
      final state = mediaSessionState(
        PlaybackState.initial,
        options: opts,
        skipBack: _s(15),
        skipForward: _s(30),
        now: now,
      );
      expect(state.processing, MediaSessionProcessing.idle);
      expect(state.visible, isFalse);
      expect(mediaSessionItem(PlaybackState.initial), isNull);
    });

    test('every engine status maps to a processing state and play flag', () {
      expect(
        {for (final s in PlaybackStatus.values) s: mediaSessionProcessing(s)},
        {
          PlaybackStatus.idle: (MediaSessionProcessing.idle, false),
          PlaybackStatus.loading: (MediaSessionProcessing.loading, false),
          PlaybackStatus.ready: (MediaSessionProcessing.ready, false),
          PlaybackStatus.playing: (MediaSessionProcessing.ready, true),
          PlaybackStatus.paused: (MediaSessionProcessing.ready, false),
          PlaybackStatus.buffering: (MediaSessionProcessing.buffering, true),
          PlaybackStatus.waiting: (MediaSessionProcessing.buffering, true),
          PlaybackStatus.completed: (MediaSessionProcessing.completed, false),
          PlaybackStatus.error: (MediaSessionProcessing.error, false),
        },
      );
    });

    test('labels carry the intervals', () {
      expect(skipBackLabel(_s(20)), 'Skip back 20 seconds');
      expect(skipForwardLabel(_s(45)), 'Skip forward 45 seconds');
    });

    test('error messages name the file, never a path', () {
      const missing = PlaybackError(
        PlaybackErrorKind.fileMissing,
        bookId: 'b',
        fileName: '02.mp3',
      );
      const decode = PlaybackError(
        PlaybackErrorKind.decode,
        bookId: 'b',
        fileName: '03.mp3',
      );
      expect(mediaSessionErrorMessage(missing), '02.mp3 is missing');
      expect(mediaSessionErrorMessage(decode), '03.mp3 cannot be played');
      expect(
        mediaSessionErrorMessage(null),
        'Playback stopped because of an error',
      );
    });

    test('compact indices are rewind, play or pause and forward', () {
      const five = [
        MediaSessionControl(MediaSessionCommand.previousChapter, 'p'),
        MediaSessionControl(MediaSessionCommand.rewind, 'r'),
        MediaSessionControl(MediaSessionCommand.play, 'Play'),
        MediaSessionControl(MediaSessionCommand.fastForward, 'f'),
        MediaSessionControl(MediaSessionCommand.nextChapter, 'n'),
      ];
      expect(compactIndicesFor(five, MediaSessionPlatform.android), [1, 2, 3]);
      // A disabled control is not published, so indices skip it.
      const disabledFirst = [
        MediaSessionControl(
          MediaSessionCommand.previousChapter,
          'p',
          enabled: false,
        ),
        ...[
          MediaSessionControl(MediaSessionCommand.rewind, 'r'),
          MediaSessionControl(MediaSessionCommand.pause, 'Pause'),
          MediaSessionControl(MediaSessionCommand.fastForward, 'f'),
        ],
      ];
      expect(compactIndicesFor(disabledFirst, MediaSessionPlatform.android), [
        0,
        1,
        2,
      ]);
      expect(compactIndicesFor(five, MediaSessionPlatform.ios), isEmpty);
    });
  });

  group('published item and state', () {
    late _Harness h;
    tearDown(() => h.dispose());

    test('a chaptered book: title, author, chapter, cover, chapter '
        'scrubber', () async {
      h = _Harness();
      await h.play(_chaptered, at: _m(12));
      final item = h.port.item!;
      expect(item.id, _chaptered);
      expect(item.title, 'Title $_chaptered');
      expect(item.artist, 'Author $_chaptered');
      expect(item.album, 'Chapter 2');
      expect(item.artwork, Uri.file('/covers/chaptered.jpg'));
      expect(item.duration, _m(10));
      expect(item.chapterScoped, isTrue);
      expect((item.chapterIndex, item.chapterCount), (1, 3));
      final state = h.port.state!;
      expect(state.processing, MediaSessionProcessing.ready);
      expect(state.playing, isTrue);
      expect(state.position, _m(2));
      expect(state.bufferedPosition, _m(10));
      expect(state.speed, 1.0);
      expect(state.systemCommands, contains(MediaSessionCommand.seek));
    });

    test('a book without chapters scrubs the whole book', () async {
      h = _Harness();
      await h.play(_plain, at: _m(25));
      final item = h.port.item!;
      expect(item.chapterScoped, isFalse);
      expect(item.duration, const Duration(hours: 1));
      expect(h.port.state!.position, _m(25));
    });

    test('a cover that is gone falls back to the default artwork', () async {
      h = _Harness(coverExists: (_) => false);
      await h.play(_chaptered);
      expect(h.port.item!.artwork, _default);
    });

    test('a book without a cover gets the default artwork', () async {
      h = _Harness(cover: null);
      await h.play(_chaptered);
      expect(h.port.item!.artwork, _default);
    });

    test('a cover given as a URI is passed on', () async {
      h = _Harness(cover: 'content://covers/1');
      await h.play(_chaptered);
      expect(h.port.item!.artwork, Uri.parse('content://covers/1'));
    });

    test('paused, then completed at the end of the book', () async {
      h = _Harness();
      await h.play(_plain, at: const Duration(hours: 1) - _s(3));
      await h.engine.pause();
      await pumpEventQueue();
      expect(h.port.state!.playing, isFalse);
      expect(h.port.state!.processing, MediaSessionProcessing.ready);
      expect(h.commands, contains(MediaSessionCommand.play));
      await h.engine.play();
      await h.advance(_s(5));
      expect(h.engine.state.status, PlaybackStatus.completed);
      expect(h.port.state!.processing, MediaSessionProcessing.completed);
      expect(h.port.state!.playing, isFalse);
      expect(h.port.state!.position, const Duration(hours: 1));
    });

    test('buffering keeps the play flag', () async {
      h = _Harness();
      await h.play(_plain);
      h.backend.simulateBuffering(true);
      await pumpEventQueue();
      expect(h.engine.state.status, PlaybackStatus.buffering);
      expect(h.port.state!.processing, MediaSessionProcessing.buffering);
      expect(h.port.state!.playing, isTrue);
    });

    test('an error is published with its message', () async {
      h = _Harness();
      await h.play(_broken, at: _m(10) - _s(2));
      await h.advance(_s(4));
      expect(h.engine.state.status, PlaybackStatus.error);
      final state = h.port.state!;
      expect(state.processing, MediaSessionProcessing.error);
      expect(state.playing, isFalse);
      expect(state.errorMessage, '2.mp3 is missing');
    });

    test('a speed change is published so the scrubber runs at it', () async {
      h = _Harness();
      await h.play(_plain);
      final count = h.port.states.length;
      await h.engine.setSpeed(1.5);
      await pumpEventQueue();
      expect(h.port.states.length, greaterThan(count));
      expect(h.port.state!.speed, 1.5);
    });

    test('a chapter change publishes a new item and restarts the '
        'scrubber', () async {
      h = _Harness();
      await h.play(_chaptered, at: _m(10) - _s(2));
      final items = h.port.items.length;
      await h.advance(_s(3));
      expect(h.port.items.length, items + 1);
      expect(h.port.item!.album, 'Chapter 2');
      expect(h.port.state!.positionAt(h.clock.now()), lessThan(_s(2)));
    });
  });

  group('throttling', () {
    late _Harness h;
    tearDown(() => h.dispose());

    test('ten minutes of playing publish no per-tick states', () async {
      h = _Harness();
      await h.play(_plain);
      final states = h.port.states.length;
      final items = h.port.items.length;
      await h.advance(_m(10));
      // The engine reported thousands of ticks (every 200 ms).
      expect(h.engine.state.position, _m(10));
      expect(h.port.states.length, states);
      expect(h.port.items.length, items);
      // What the platform extrapolates is where the engine is.
      expect(h.port.state!.positionAt(h.clock.now()), _m(10));
    });

    test('a seek while playing is published', () async {
      h = _Harness();
      await h.play(_plain);
      final states = h.port.states.length;
      await h.engine.seek(_m(30));
      await pumpEventQueue();
      expect(h.port.states.length, greaterThan(states));
      expect(h.port.state!.positionAt(h.clock.now()), _m(30));
    });

    test('a small seek within the tolerance is not', () async {
      h = _Harness();
      await h.play(_plain, at: _m(5));
      final states = h.port.states.length;
      await h.engine.seek(_m(5) + const Duration(milliseconds: 500));
      await pumpEventQueue();
      expect(h.port.states.length, states);
    });

    test('a changed interval is published on refresh', () async {
      h = _Harness();
      await h.load(_plain);
      await h.engine.setSkipBackInterval(_s(45));
      h.controller.refresh();
      expect(
        h.port.state!.control(MediaSessionCommand.rewind)!.label,
        'Skip back 45 seconds',
      );
    });

    test('a changed interval is published without a refresh call', () async {
      h = _Harness();
      await h.load(_plain);
      await h.engine.setSkipForwardInterval(_s(45));
      await pumpEventQueue();
      expect(
        h.port.state!.control(MediaSessionCommand.fastForward)!.label,
        'Skip forward 45 seconds',
      );
    });

    test('equal items are never published twice', () async {
      h = _Harness();
      await h.play(_chaptered);
      await h.engine.pause();
      await h.engine.play();
      await pumpEventQueue();
      for (var i = 1; i < h.port.items.length; i++) {
        expect(h.port.items[i], isNot(h.port.items[i - 1]));
      }
    });
  });

  group('actions per platform', () {
    late _Harness h;
    tearDown(() => h.dispose());

    test(
      'Android: five actions in order, compact rewind/play/forward',
      () async {
        h = _Harness();
        await h.play(_chaptered, at: _m(12));
        expect(h.commands, [
          MediaSessionCommand.previousChapter,
          MediaSessionCommand.rewind,
          MediaSessionCommand.pause,
          MediaSessionCommand.fastForward,
          MediaSessionCommand.nextChapter,
        ]);
        expect(h.port.state!.controls.length, androidMaxControls);
        expect(h.port.state!.compactIndices, [1, 2, 3]);
        expect(h.port.state!.overflow, isEmpty);
        expect(
          [for (final c in h.port.state!.controls) c.label],
          [
            'Previous chapter',
            'Skip back 15 seconds',
            'Pause',
            'Skip forward 30 seconds',
            'Next chapter',
          ],
        );
      },
    );

    test('Android: Add bookmark overflows, never a sixth action', () async {
      h = _Harness(bookmarks: true);
      await h.play(_chaptered, at: _m(12));
      expect(h.port.state!.controls.length, androidMaxControls);
      expect(h.port.state!.overflow, [
        const MediaSessionControl(
          MediaSessionCommand.addBookmark,
          'Add bookmark',
        ),
      ]);
    });

    test('Android: next chapter is disabled in the last chapter', () async {
      h = _Harness();
      await h.play(_chaptered, at: _m(25));
      final next = h.port.state!.control(MediaSessionCommand.nextChapter)!;
      expect(next.enabled, isFalse);
      expect(
        h.port.state!.commands,
        isNot(contains(MediaSessionCommand.nextChapter)),
      );
    });

    test('Android: no chapter actions for a book without chapters', () async {
      h = _Harness();
      await h.play(_plain);
      expect(h.commands, [
        MediaSessionCommand.rewind,
        MediaSessionCommand.pause,
        MediaSessionCommand.fastForward,
      ]);
      expect(h.port.state!.compactIndices, [0, 1, 2]);
    });

    test('iOS: rewind, play or pause, forward; chapters only on a '
        'headset route', () async {
      h = _Harness(platform: MediaSessionPlatform.ios, bookmarks: true);
      await h.play(_chaptered, at: _m(12));
      expect(h.commands, [
        MediaSessionCommand.rewind,
        MediaSessionCommand.pause,
        MediaSessionCommand.fastForward,
      ]);
      expect(h.port.state!.overflow, isEmpty);
      expect(h.port.state!.compactIndices, isEmpty);
      h.controller.updateOptions(
        h.controller.options.copyWith(chapterCommandsOnIos: true),
      );
      expect(h.commands, [
        MediaSessionCommand.previousChapter,
        MediaSessionCommand.rewind,
        MediaSessionCommand.pause,
        MediaSessionCommand.fastForward,
        MediaSessionCommand.nextChapter,
      ]);
    });
  });

  group('commands', () {
    late _Harness h;
    tearDown(() => h.dispose());

    test('play and pause', () async {
      h = _Harness();
      await h.load(_plain);
      await h.controller.handle(MediaSessionCommand.play);
      expect(h.engine.state.status, PlaybackStatus.playing);
      await h.controller.handle(MediaSessionCommand.pause);
      expect(h.engine.state.status, PlaybackStatus.paused);
    });

    test('seek is relative to the chapter when chapter scoped', () async {
      h = _Harness();
      await h.load(_chaptered, at: _m(12));
      await h.controller.handle(MediaSessionCommand.seek, position: _m(5));
      expect(h.engine.state.position, _m(15));
      await h.controller.handle(MediaSessionCommand.seek, position: _m(60));
      expect(h.engine.state.position, _m(30));
    });

    test('seek is book-wide without chapters', () async {
      h = _Harness();
      await h.load(_plain);
      await h.controller.handle(MediaSessionCommand.seek, position: _m(20));
      expect(h.engine.state.position, _m(20));
    });

    test('rewind and forward use the configured intervals', () async {
      h = _Harness();
      await h.load(_plain, at: _m(10));
      await h.engine.setSkipBackInterval(_s(20));
      await h.engine.setSkipForwardInterval(_s(45));
      await h.controller.handle(MediaSessionCommand.fastForward);
      expect(h.engine.state.position, _m(10) + _s(45));
      await h.controller.handle(MediaSessionCommand.rewind);
      expect(h.engine.state.position, _m(10) + _s(25));
    });

    test('chapter commands move chapters', () async {
      h = _Harness();
      await h.load(_chaptered, at: _m(12));
      await h.controller.handle(MediaSessionCommand.nextChapter);
      expect(h.engine.state.position, _m(20));
      await h.controller.handle(MediaSessionCommand.previousChapter);
      expect(h.engine.state.position, _m(10));
    });

    test('chapter commands do nothing without chapters', () async {
      h = _Harness();
      await h.load(_plain, at: _m(12));
      await h.controller.handle(MediaSessionCommand.nextChapter);
      await h.controller.handle(MediaSessionCommand.previousChapter);
      expect(h.engine.state.position, _m(12));
    });

    test('play in an error that offers retry retries', () async {
      h = _Harness();
      await h.play(_broken, at: _m(10) - _s(2));
      await h.advance(_s(4));
      expect(h.engine.state.status, PlaybackStatus.error);
      expect(h.engine.state.error!.canRetry, isTrue);
      h.backend.missingLocations.clear();
      await h.controller.handle(MediaSessionCommand.play);
      expect(h.engine.state.status, isNot(PlaybackStatus.error));
    });

    test('add bookmark is reserved and does nothing', () async {
      h = _Harness();
      await h.play(_plain, at: _m(3));
      await h.controller.handle(MediaSessionCommand.addBookmark);
      expect(h.engine.state.status, PlaybackStatus.playing);
    });
  });

  group('service lifecycle', () {
    late _Harness h;
    tearDown(() => h.dispose());

    test('foreground while playing, not while paused', () async {
      h = _Harness();
      await h.play(_plain);
      expect(h.port.foreground, isTrue);
      expect(h.port.notificationShown, isTrue);
      await h.engine.pause();
      await pumpEventQueue();
      expect(h.port.foreground, isFalse);
      // Paused: the notification stays (dismissible on Android).
      expect(h.port.notificationShown, isTrue);
    });

    test('stop saves, removes the notification and comes back on '
        'play', () async {
      h = _Harness();
      await h.play(_plain, at: _m(4));
      await h.advance(_s(10));
      await h.controller.handle(MediaSessionCommand.stop);
      expect(h.engine.state.status, PlaybackStatus.paused);
      expect(h.port.notificationShown, isFalse);
      expect(h.port.foreground, isFalse);
      // Further engine events while stopped publish nothing.
      final states = h.port.states.length;
      await h.engine.seek(_m(1));
      await pumpEventQueue();
      expect(h.port.states.length, states);
      // Playing again (from the app) brings the session back.
      await h.engine.play();
      await pumpEventQueue();
      expect(h.port.notificationShown, isTrue);
      expect(h.port.foreground, isTrue);
      expect(h.port.item!.id, _plain);
    });

    test('task removed while playing keeps playing', () async {
      h = _Harness();
      await h.play(_plain, at: _m(4));
      expect(
        await h.controller.onTaskRemoved(),
        TaskRemovedOutcome.keptPlaying,
      );
      await h.advance(_s(30));
      expect(h.engine.state.status, PlaybackStatus.playing);
      expect(h.port.foreground, isTrue);
      expect(h.port.notificationShown, isTrue);
    });

    test('task removed while paused saves and stops', () async {
      h = _Harness();
      await h.play(_plain, at: _m(4));
      await h.advance(_s(7));
      await h.engine.pause();
      expect(await h.controller.onTaskRemoved(), TaskRemovedOutcome.stopped);
      expect(h.port.notificationShown, isFalse);
      expect(h.engine.state.position, _m(4) + _s(7));
    });

    test('dispose stops publishing', () async {
      h = _Harness();
      await h.play(_plain);
      await h.controller.dispose();
      final states = h.port.states.length;
      await h.engine.pause();
      await pumpEventQueue();
      expect(h.port.states.length, states);
    });

    test('no car surfaces: nothing to browse', () {
      h = _Harness();
      expect(h.controller.browsableItems, isEmpty);
    });
  });

  test('positionAt extrapolates at the published speed', () {
    final t = DateTime.utc(2026);
    final s = MediaSessionState(
      processing: MediaSessionProcessing.ready,
      playing: true,
      position: _m(1),
      bufferedPosition: _m(10),
      speed: 2,
      updateTime: t,
    );
    expect(s.positionAt(t.add(_s(10))), _m(1) + _s(20));
    expect(s.positionAt(t.add(_m(10))), _m(10));
    expect(MediaSessionState.idle(t).positionAt(t.add(_m(1))), Duration.zero);
  });
}
