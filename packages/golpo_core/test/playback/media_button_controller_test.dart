@Tags(['playback-background'])
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

Duration _m(int m) => Duration(minutes: m);

const _book = 'book';
const _other = 'other';
const _broken = 'broken';
const _window = Duration(milliseconds: 400);
const _inside = Duration(milliseconds: 399);

PlayableBook _playable(String id, {bool chapters = true}) => PlayableBook(
  id: id,
  title: 'Title $id',
  files: [
    PlayableFile(index: 0, location: '/books/$id/1.mp3', duration: _m(30)),
  ],
  chapters: chapters
      ? [
          for (var i = 0; i < 3; i++)
            PlayableChapter(
              index: i,
              title: 'Chapter ${i + 1}',
              start: _m(10 * i),
              end: _m(10 * (i + 1)),
            ),
        ]
      : const [],
);

final class _Rig {
  _Rig() {
    source
      ..add(_playable(_book))
      ..add(_playable(_other, chapters: false))
      ..add(_playable(_broken));
    backend = FakeAudioBackend(
      clock,
      durations: {
        '/books/$_book/1.mp3': _m(30),
        '/books/$_other/1.mp3': _m(30),
      },
      missingLocations: {'/books/$_broken/1.mp3'},
    );
    store = FakePlaybackStore(clock, {
      _book: _m(30).inMilliseconds,
      _other: _m(30).inMilliseconds,
      _broken: _m(30).inMilliseconds,
    });
    engine = PlaybackEngine(
      backend: backend,
      store: store,
      source: source,
      clock: clock,
    );
    session = MediaSessionController(
      engine: engine,
      port: FakeMediaSessionPort(),
      clock: clock,
      options: const MediaSessionOptions(
        platform: MediaSessionPlatform.android,
      ),
    )..start();
    buttons = MediaButtonController(
      controller: session,
      clock: clock,
      openLastPlayed: () async {
        opened++;
        final id = await store.lastPlayedBookId();
        if (id == null) return;
        await engine.load(id);
        await engine.play();
      },
    );
  }

  final clock = FakeClock();
  final source = FakeBookSource();
  late final FakeAudioBackend backend;
  late final FakePlaybackStore store;
  late final PlaybackEngine engine;
  late final MediaSessionController session;
  late final MediaButtonController buttons;
  int opened = 0;

  Future<void> playing([String id = _book]) async {
    await engine.load(id);
    await engine.play();
    await advance(const Duration(seconds: 1));
    expect(engine.state.status, PlaybackStatus.playing);
  }

  Future<void> advance(Duration by) async {
    clock.advance(by);
    await pumpEventQueue();
  }

  /// A hook press now (not awaited: it completes when the window ends).
  void hook() => unawaited(buttons.press(MediaButtonEvent.hook));

  PlaybackStatus get status => engine.state.status;
  int? get chapter => engine.state.chapterIndex;
}

void main() {
  late _Rig r;
  setUp(() => r = _Rig());

  group('hook', () {
    test('one press pauses a playing book, after the window', () async {
      await r.playing();
      r.hook();
      await r.advance(_inside);
      expect(r.status, PlaybackStatus.playing, reason: 'still waiting');
      await r.advance(const Duration(milliseconds: 1));
      expect(r.status, PlaybackStatus.paused);
    });

    test('one press plays a paused book', () async {
      await r.playing();
      await r.engine.pause();
      r.hook();
      await r.advance(_window);
      expect(r.status, PlaybackStatus.playing);
    });

    test('one press plays a book that was loaded and never played', () async {
      await r.engine.load(_book);
      r.hook();
      await r.advance(_window);
      expect(r.status, PlaybackStatus.playing);
    });

    test('two presses inside the window go to the next chapter', () async {
      await r.playing();
      r.hook();
      await r.advance(_inside);
      r.hook();
      await r.advance(_window);
      expect(r.chapter, 1);
      expect(r.status, PlaybackStatus.playing, reason: 'never paused');
    });

    test('a second press just outside the window is a new gesture', () async {
      await r.playing();
      r.hook();
      await r.advance(_window);
      expect(r.status, PlaybackStatus.paused);
      r.hook();
      await r.advance(_window);
      expect(r.status, PlaybackStatus.playing);
      expect(r.chapter, 0);
    });

    test('the window restarts with every press', () async {
      await r.playing();
      r.hook();
      await r.advance(_inside);
      r.hook();
      await r.advance(_inside);
      expect(r.chapter, 0, reason: 'still counting');
      await r.advance(const Duration(milliseconds: 1));
      expect(r.chapter, 1);
    });

    test('three presses go to the previous chapter at once', () async {
      await r.playing();
      await r.engine.nextChapter();
      expect(r.chapter, 1);
      r.hook();
      r.hook();
      r.hook();
      await pumpEventQueue();
      expect(r.chapter, 0);
      await r.advance(_window);
      expect(r.chapter, 0, reason: 'a fourth press starts a new gesture');
      expect(r.status, PlaybackStatus.playing);
    });

    test('a double press in a book without chapters does nothing', () async {
      await r.playing(_other);
      r.hook();
      r.hook();
      await r.advance(_window);
      expect(r.status, PlaybackStatus.playing);
      expect(r.engine.state.position, lessThan(_m(1)));
    });

    test('the future completes when the gesture was carried out', () async {
      await r.playing();
      var done = false;
      final f = r.buttons.press(MediaButtonEvent.hook).then((_) => done = true);
      await pumpEventQueue();
      expect(done, isFalse);
      r.clock.advance(_window);
      await f;
      expect(done, isTrue);
      expect(r.status, PlaybackStatus.paused);
    });

    test('dispose drops a gesture and completes its future', () async {
      await r.playing();
      final f = r.buttons.press(MediaButtonEvent.hook);
      r.buttons.dispose();
      await f;
      await r.advance(_window);
      expect(r.status, PlaybackStatus.playing);
    });

    test('a press in an error that offers retry retries', () async {
      await r.engine.load(_broken);
      await r.engine.play();
      await pumpEventQueue();
      expect(r.status, PlaybackStatus.error);
      r.hook();
      await r.advance(_window);
      // Retrying the same broken file fails again, with no exception.
      expect(r.status, PlaybackStatus.error);
    });

    test('a press while the book is loading ends up playing', () async {
      final load = r.engine.load(_book);
      r.hook();
      await load;
      await r.advance(_window);
      expect(r.status, PlaybackStatus.playing);
    });
  });

  group('explicit keys', () {
    test('play and pause act at once', () async {
      await r.playing();
      await r.buttons.press(MediaButtonEvent.pause);
      expect(r.status, PlaybackStatus.paused);
      await r.buttons.press(MediaButtonEvent.play);
      expect(r.status, PlaybackStatus.playing);
    });

    test('next and previous move chapters at once', () async {
      await r.playing();
      await r.buttons.press(MediaButtonEvent.next);
      expect(r.chapter, 1);
      await r.buttons.press(MediaButtonEvent.next);
      expect(r.chapter, 2);
      await r.buttons.press(MediaButtonEvent.previous);
      expect(r.chapter, 1);
    });

    test('next and previous are ignored without chapters', () async {
      await r.playing(_other);
      await r.buttons.press(MediaButtonEvent.next);
      await r.buttons.press(MediaButtonEvent.previous);
      expect(r.status, PlaybackStatus.playing);
      expect(r.engine.state.position, lessThan(_m(1)));
    });

    test('an explicit key does not disturb a hook gesture', () async {
      await r.playing();
      r.hook();
      await r.buttons.press(MediaButtonEvent.next);
      expect(r.chapter, 1);
      await r.advance(_window);
      expect(r.status, PlaybackStatus.paused);
    });
  });

  group('no book loaded', () {
    test('play starts the last played book', () async {
      await r.playing(_other);
      await r.engine.pause();
      // Nothing loaded any more: a fresh engine over the same store.
      final fresh = PlaybackEngine(
        backend: r.backend,
        store: r.store,
        source: r.source,
        clock: r.clock,
      );
      final buttons = MediaButtonController(
        controller: MediaSessionController(
          engine: fresh,
          port: FakeMediaSessionPort(),
          clock: r.clock,
          options: const MediaSessionOptions(
            platform: MediaSessionPlatform.android,
          ),
        ),
        clock: r.clock,
        openLastPlayed: () async {
          final id = await r.store.lastPlayedBookId();
          await fresh.load(id!);
          await fresh.play();
        },
      );
      await buttons.press(MediaButtonEvent.play);
      await pumpEventQueue();
      expect(fresh.state.status, PlaybackStatus.playing);
      expect(fresh.state.book?.id, _other);
    });

    test(
      'a hook press with no last played book asks the opener and stays idle',
      () async {
        r.hook();
        await r.advance(_window);
        expect(r.opened, 1);
        expect(r.status, PlaybackStatus.idle);
        expect(r.backend.status.isSounding, isFalse);
      },
    );

    test('a double hook press starts the book once', () async {
      r.hook();
      r.hook();
      await r.advance(_window);
      expect(r.opened, 1);
    });

    test('pause, next and previous do nothing', () async {
      await r.buttons.press(MediaButtonEvent.pause);
      await r.buttons.press(MediaButtonEvent.next);
      await r.buttons.press(MediaButtonEvent.previous);
      expect(r.opened, 0);
      expect(r.status, PlaybackStatus.idle);
    });

    test('without an opener nothing happens', () async {
      r.buttons.openLastPlayed = null;
      await r.buttons.press(MediaButtonEvent.play);
      expect(r.status, PlaybackStatus.idle);
    });

    test('a failing opener is swallowed', () async {
      r.buttons.openLastPlayed = () async => throw StateError('boom');
      await r.buttons.press(MediaButtonEvent.play);
      expect(r.status, PlaybackStatus.idle);
    });
  });
}
