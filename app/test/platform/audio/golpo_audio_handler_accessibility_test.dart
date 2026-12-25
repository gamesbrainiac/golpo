// The media controls with notification permission denied (PLY-213) and their
// labels and text: the handler never reads the permission, so a refusal
// changes nothing it publishes or does; the controls carry labels with the
// configured intervals that follow the setting; and the notification text is
// the book title, chapter and author, never a file name.
@Timeout(Duration(seconds: 30))
library;

import 'package:audio_service/audio_service.dart' as svc;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/audio/golpo_audio_handler.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

Duration _m(int m) => Duration(minutes: m);

const _id = 'book';

PlayableBook _book({
  required String title,
  String? author = 'Bram Stoker',
  int chapters = 3,
}) => PlayableBook(
  id: _id,
  title: title,
  author: author,
  files: [
    PlayableFile(
      index: 0,
      location: '/books/$_id/1.mp3',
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
  _Rig(PlayableBook book, {MediaSessionPlatform? platform, int chapters = 3}) {
    source.add(book);
    final backend = FakeAudioBackend(
      clock,
      durations: {'/books/$_id/1.mp3': _m(10 * chapters)},
    );
    engine = PlaybackEngine(
      backend: backend,
      store: FakePlaybackStore(clock, {_id: 0}),
      source: source,
      clock: clock,
    );
    handler = GolpoAudioHandler(
      platform: platform ?? MediaSessionPlatform.android,
      clock: clock,
      bookmarks: true,
    );
  }

  final clock = FakeClock();
  final source = FakeBookSource();
  late final PlaybackEngine engine;
  late final GolpoAudioHandler handler;

  svc.PlaybackState get state => handler.playbackState.value;
  svc.MediaItem get item => handler.mediaItem.value!;

  Future<void> playing() async {
    await handler.attach(engine);
    await engine.load(_id);
    await engine.play();
    await pumpEventQueue();
  }

  Future<void> dispose() async {
    await handler.detach();
    await engine.dispose();
  }
}

void main() {
  late _Rig rig;
  tearDown(() => rig.dispose());

  group('notification permission denied', () {
    // The handler has no notion of the permission: the session and the
    // foreground service (audio_service's `startForeground`, which Android
    // allows without POST_NOTIFICATIONS) follow the published state alone.
    // The permission policy is asked once, at the first play, by the app.
    test('the denied policy asks once; the session works as ever', () async {
      final port = FakeNotificationPermissionPort()
        ..answer = NotificationPermissionStatus.denied;
      final policy = NotificationPermissionPolicy(
        port: port,
        settings: InMemoryPlaybackSettingsStore(),
      );
      await policy.askOnFirstPlay();
      expect(port.requests, 1);

      rig = _Rig(_book(title: 'Dracula'));
      await rig.playing();
      expect(rig.state.playing, isTrue);
      expect(rig.state.processingState, svc.AudioProcessingState.ready);
      expect(
        rig.state.systemActions,
        containsAll([svc.MediaAction.seek, svc.MediaAction.playPause]),
      );
      expect(rig.state.controls.length, 6); // five buttons + Add bookmark

      // Headset and lock-screen commands work, pause and play included.
      final press = rig.handler.click();
      rig.clock.advance(const Duration(milliseconds: 500));
      await press;
      await pumpEventQueue();
      expect(rig.engine.state.isPlaying, isFalse);
      await rig.handler.play();
      await rig.handler.seek(_m(2));
      await rig.handler.fastForward();
      await rig.handler.skipToNext();
      await pumpEventQueue();
      expect(rig.engine.state.isPlaying, isTrue);
      expect(rig.engine.state.chapterIndex, 1);

      // Playing on and on never asks again.
      await policy.askOnFirstPlay();
      expect(port.requests, 1);
    });

    test('iOS card is published with no permission involved', () async {
      rig = _Rig(
        _book(title: 'Dracula', chapters: 1),
        platform: MediaSessionPlatform.ios,
        chapters: 1,
      );
      await rig.playing();
      expect(rig.state.playing, isTrue);
      expect(rig.state.controls.map((c) => c.action), [
        svc.MediaAction.rewind,
        svc.MediaAction.pause,
        svc.MediaAction.fastForward,
      ]);
    });
  });

  group('labels', () {
    test('skip labels carry the interval and follow the setting', () async {
      rig = _Rig(_book(title: 'Dracula'));
      await rig.playing();
      List<String> labels() => [for (final c in rig.state.controls) c.label];
      expect(labels(), [
        'Previous chapter',
        'Skip back 15 seconds',
        'Pause',
        'Skip forward 30 seconds',
        'Next chapter',
        'Add bookmark',
      ]);
      await rig.engine.setSkipBackInterval(const Duration(seconds: 45));
      await rig.engine.setSkipForwardInterval(const Duration(seconds: 10));
      await pumpEventQueue();
      expect(labels(), contains('Skip back 45 seconds'));
      expect(labels(), contains('Skip forward 10 seconds'));
      expect(labels(), isNot(contains('Skip back 15 seconds')));
    });

    test('every control has a label, and the custom ones are named', () async {
      rig = _Rig(_book(title: 'Dracula'));
      await rig.playing();
      for (final c in rig.state.controls) {
        expect(c.label.trim(), isNotEmpty);
      }
      final custom = [
        for (final c in rig.state.controls)
          if (c.customAction != null) (c.customAction!.name, c.label),
      ];
      expect(custom, contains((addBookmarkActionName, 'Add bookmark')));
    });
  });

  group('notification text', () {
    Future<void> shows(
      PlayableBook book, {
      required String title,
      required String? subtitle,
      int chapters = 3,
    }) async {
      rig = _Rig(book, chapters: chapters);
      await rig.playing();
      expect(rig.item.displayTitle, title);
      expect(rig.item.title, title);
      expect(rig.item.displaySubtitle, subtitle);
    }

    test('chaptered book: title, "Chapter N · Author"', () async {
      await shows(
        _book(title: 'Dracula'),
        title: 'Dracula',
        subtitle: 'Chapter 1 · Bram Stoker',
      );
      expect(rig.item.album, 'Part 1');
    });

    test('single-file book: the author alone', () async {
      await shows(
        _book(title: 'Dracula', chapters: 1),
        chapters: 1,
        title: 'Dracula',
        subtitle: 'Bram Stoker',
      );
    });

    test('a book without author and chapters has no second line', () async {
      await shows(
        _book(title: 'Dracula', author: null, chapters: 1),
        chapters: 1,
        title: 'Dracula',
        subtitle: null,
      );
    });

    test('a file name as title reads Untitled book', () async {
      await shows(
        _book(title: 'chapter01.mp3', chapters: 1),
        chapters: 1,
        title: 'Untitled book',
        subtitle: 'Bram Stoker',
      );
    });

    test('Bengali and right-to-left text is unmodified', () async {
      await shows(
        _book(
          title: 'পথের পাঁচালী',
          author: 'বিভূতিভূষণ বন্দ্যোপাধ্যায়',
          chapters: 1,
        ),
        chapters: 1,
        title: 'পথের পাঁচালী',
        subtitle: 'বিভূতিভূষণ বন্দ্যোপাধ্যায়',
      );
      await rig.dispose();
      await shows(
        _book(title: 'ألف ليلة وليلة', author: 'مجهول', chapters: 1),
        chapters: 1,
        title: 'ألف ليلة وليلة',
        subtitle: 'مجهول',
      );
    });

    test('a very long title is cut', () async {
      rig = _Rig(_book(title: 'T' * 400, chapters: 1), chapters: 1);
      await rig.playing();
      expect(rig.item.title.length, PlaybackLimits.mediaSessionTextLimit + 1);
      expect(rig.item.title, endsWith('…'));
    });
  });
}
