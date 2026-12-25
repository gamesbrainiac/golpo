// The iOS lock-screen and Control Centre card (PLY-212): which remote
// commands the handler enables for each route kind and setting, the live
// switch when the route changes, the now-playing fields (item length,
// position, speed) and the skip-interval resend. The engine is the real one
// on the core fakes; the platform plugin is not involved, so what iOS draws
// from these controls (audio_service's `AudioServicePlugin.m`) is checked on
// a device (docs/playback-device-checklist.md, checks 22 to 27).
@Tags(['playback-background'])
@Timeout(Duration(seconds: 30))
library;

import 'package:audio_service/audio_service.dart' as svc;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/output_route_providers.dart';
import 'package:golpo/platform/audio/golpo_audio_handler.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

Duration _m(int m) => Duration(minutes: m);
Duration _s(int s) => Duration(seconds: s);

const _book = 'dracula';

PlayableBook _dracula({int chapters = 3}) => PlayableBook(
  id: _book,
  title: 'Dracula',
  author: 'Bram Stoker',
  files: [
    PlayableFile(
      index: 0,
      location: '/books/$_book/1.mp3',
      duration: _m(10 * chapters),
    ),
  ],
  chapters: [
    for (var i = 0; i < chapters; i++)
      PlayableChapter(
        index: i,
        title: 'Part ${i + 1}',
        start: _m(10 * i),
        end: _m(10 * (i + 1)),
      ),
  ],
);

Future<void> _settle() async {
  for (var i = 0; i < 3; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

final class _Rig {
  _Rig({
    MediaSessionPlatform platform = MediaSessionPlatform.ios,
    bool resend = false,
  }) {
    source.add(_dracula());
    backend = FakeAudioBackend(
      clock,
      durations: {'/books/$_book/1.mp3': _m(30)},
    );
    engine = PlaybackEngine(
      backend: backend,
      store: FakePlaybackStore(clock, {_book: 0}),
      source: source,
      clock: clock,
    );
    handler = GolpoAudioHandler(
      platform: platform,
      clock: clock,
      configureSkipIntervals: resend
          ? (back, forward) async {
              resent.add((back, forward));
              published.add('configure');
            }
          : null,
      appliedSkipBack: resend ? engine.skipBackInterval : null,
      appliedSkipForward: resend ? engine.skipForwardInterval : null,
    );
    handler.playbackState.skip(1).listen((s) {
      published.add(s.controls.map((c) => c.action.name).join(','));
    });
  }

  final clock = FakeClock();
  final source = FakeBookSource();
  late final FakeAudioBackend backend;
  late final PlaybackEngine engine;
  late final GolpoAudioHandler handler;
  final resent = <(Duration, Duration)>[];
  final published = <String>[];

  svc.PlaybackState get state => handler.playbackState.value;
  svc.MediaItem get item => handler.mediaItem.value!;
  List<svc.MediaAction> get actions => [
    for (final c in state.controls) c.action,
  ];

  Future<void> playing({Duration at = Duration.zero}) async {
    await handler.attach(engine);
    await engine.load(_book);
    await engine.seek(at);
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

  const speakerCard = [
    svc.MediaAction.rewind,
    svc.MediaAction.pause,
    svc.MediaAction.fastForward,
  ];
  const headsetCard = [
    svc.MediaAction.skipToPrevious,
    svc.MediaAction.rewind,
    svc.MediaAction.pause,
    svc.MediaAction.fastForward,
    svc.MediaAction.skipToNext,
  ];

  group('controls by route kind', () {
    test('phone speaker: skip buttons only, no chapter commands', () async {
      rig = _Rig();
      await rig.playing(at: _m(12));
      expect(rig.actions, speakerCard);
      expect(rig.state.systemActions, contains(svc.MediaAction.seek));
      expect(rig.state.systemActions, contains(svc.MediaAction.playPause));
    });

    for (final (kind, on) in [
      (OutputKind.phoneSpeaker, false),
      (OutputKind.wiredHeadphones, true),
      (OutputKind.bluetooth, true),
      (OutputKind.car, true),
      (OutputKind.airPlay, false),
      (OutputKind.cast, false),
      (OutputKind.unknown, false),
    ]) {
      test('${kind.name}: chapter commands ${on ? 'on' : 'off'}', () async {
        rig = _Rig();
        await rig.playing(at: _m(12));
        rig.handler.updateChapterCommands(
          OutputRoute(kind: kind, name: 'x').enablesChapterCommands,
        );
        await pumpEventQueue();
        expect(rig.actions, on ? headsetCard : speakerCard);
      });
    }

    test(
      'the route changing mid-playback switches the commands live',
      () async {
        rig = _Rig();
        final route = FakeOutputRouteSource();
        final container = ProviderContainer(
          overrides: [outputRouteSourceProvider.overrideWithValue(route)],
        );
        addTearDown(container.dispose);
        container.read(
          Provider<void>(
            (ref) => syncChapterCommandsWithRoute(
              ref,
              ({required chapterCommands}) =>
                  rig.handler.updateChapterCommands(chapterCommands),
            ),
          ),
        );
        await rig.playing(at: _m(12));
        await _settle();
        expect(rig.actions, speakerCard);

        route.route = const OutputRoute(
          kind: OutputKind.bluetooth,
          name: 'Buds',
        );
        await _settle();
        expect(rig.actions, headsetCard);
        expect(rig.state.playing, isTrue);

        route.route = OutputRoute.phoneSpeaker;
        await _settle();
        expect(rig.actions, speakerCard);
      },
    );

    test('a route known before the engine attaches still applies', () async {
      rig = _Rig();
      rig.handler.updateChapterCommands(true);
      await rig.playing(at: _m(12));
      expect(rig.actions, headsetCard);
    });

    test('the last chapter has no next command on a headset', () async {
      rig = _Rig();
      await rig.playing(at: _m(25));
      rig.handler.updateChapterCommands(true);
      await pumpEventQueue();
      expect(rig.actions, [
        svc.MediaAction.skipToPrevious,
        svc.MediaAction.rewind,
        svc.MediaAction.pause,
        svc.MediaAction.fastForward,
      ]);
    });

    test('headset next and previous move chapters', () async {
      rig = _Rig();
      await rig.playing(at: _m(12));
      rig.handler.updateChapterCommands(true);
      await rig.handler.skipToNext();
      expect(rig.engine.state.chapterIndex, 2);
      await rig.handler.skipToPrevious();
      expect(rig.engine.state.chapterIndex, 1);
    });

    test('Android keeps its five buttons whatever the route', () async {
      rig = _Rig(platform: MediaSessionPlatform.android);
      await rig.playing(at: _m(12));
      final before = rig.actions;
      rig.handler.updateChapterCommands(true);
      await pumpEventQueue();
      rig.handler.updateChapterCommands(false);
      await pumpEventQueue();
      expect(rig.actions, before);
      expect(before, headsetCard);
    });
  });

  group('now-playing fields', () {
    test('no output icon: no output text or extras on iOS', () async {
      rig = _Rig();
      await rig.playing(at: _m(12));
      rig.handler.updateRoute(
        const OutputRoute(kind: OutputKind.bluetooth, name: 'Buds'),
      );
      await pumpEventQueue();
      expect(rig.item.displayDescription, isNull);
      expect(rig.item.extras, isNot(contains('outputKind')));
      expect(rig.item.extras, isNot(contains('outputDescription')));
    });

    test('title, chapter and author, scrubber length of the chapter', () async {
      rig = _Rig();
      await rig.playing(at: _m(12));
      expect(rig.item.displayTitle, 'Dracula');
      expect(rig.item.displaySubtitle, 'Chapter 2 · Bram Stoker');
      expect(rig.item.duration, _m(10));
      expect(rig.state.updatePosition, _m(2));
    });

    for (final speed in [0.75, 1.0, 1.5, 2.0]) {
      test('elapsed, duration and rate at ${speed}x', () async {
        rig = _Rig();
        await rig.playing(at: _m(12));
        await rig.engine.setSpeed(speed);
        rig.clock.advance(_s(30));
        await pumpEventQueue();
        final s = rig.state;
        expect(s.playing, isTrue);
        expect(s.speed, speed);
        // The plugin sends position at the update time and the rate; the
        // system extrapolates from there.
        final shown =
            s.updatePosition +
            rig.clock.now().difference(s.updateTime) * s.speed;
        final real = rig.engine.state.positionInChapter;
        expect((shown - real).abs(), lessThanOrEqualTo(_s(1)));
        expect(real, _m(2) + Duration(milliseconds: (30000 * speed).round()));
        expect(rig.item.duration, _m(10));
      });
    }

    test('across a chapter boundary the length and position restart', () async {
      rig = _Rig();
      await rig.playing(at: _m(10) - _s(4));
      expect(rig.item.displaySubtitle, 'Chapter 1 · Bram Stoker');
      rig.clock.advance(_s(5));
      await pumpEventQueue();
      expect(rig.item.displaySubtitle, 'Chapter 2 · Bram Stoker');
      expect(rig.item.duration, _m(10));
      expect(rig.state.updatePosition, lessThan(_s(5)));
    });

    test('paused: the card stays with rate zero for the system', () async {
      rig = _Rig();
      await rig.playing(at: _m(12));
      await rig.handler.pause();
      await pumpEventQueue();
      expect(rig.state.playing, isFalse);
      expect(rig.state.processingState, svc.AudioProcessingState.ready);
      expect(rig.actions.contains(svc.MediaAction.play), isTrue);
      await rig.handler.play();
      await pumpEventQueue();
      expect(rig.engine.state.isPlaying, isTrue);
    });

    test('scrubbing seeks inside the chapter', () async {
      rig = _Rig();
      await rig.playing(at: _m(12));
      await rig.handler.seek(_m(5));
      expect(rig.engine.state.position, _m(15));
    });
  });

  group('skip intervals', () {
    test(
      'a changed interval is sent again and the buttons are re-enabled',
      () async {
        rig = _Rig(resend: true);
        await rig.playing(at: _m(12));
        expect(rig.resent, isEmpty);
        rig.published.clear();
        await rig.engine.setSkipBackInterval(_s(20));
        await pumpEventQueue();
        expect(rig.resent, [(_s(20), _s(30))]);
        expect(rig.engine.skipForwardInterval, _s(30));
        final after = rig.published.skipWhile((e) => e != 'configure').toList();
        final off = after.indexOf('pause');
        expect(off, greaterThan(0), reason: 'rewind and forward left out');
        expect(after[off + 1], 'rewind,pause,fastForward');
        expect(after.last, 'rewind,pause,fastForward');
        expect(rig.state.controls.first.label, 'Skip back 20 seconds');
      },
    );

    test('an unchanged setting sends nothing', () async {
      rig = _Rig(resend: true);
      await rig.playing(at: _m(12));
      await rig.engine.setSkipBackInterval(rig.engine.skipBackInterval);
      await rig.engine.setSpeed(1.5);
      await pumpEventQueue();
      expect(rig.resent, isEmpty);
    });

    test('no resend function (Android): nothing to do', () async {
      rig = _Rig(platform: MediaSessionPlatform.android);
      await rig.playing(at: _m(12));
      await rig.engine.setSkipForwardInterval(_s(45));
      await pumpEventQueue();
      expect(rig.resent, isEmpty);
    });
  });
}
