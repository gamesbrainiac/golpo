// The sleep timer runs where the engine and the audio_service handler run, so
// it stops playback with no widget tree at all (the screen locked, the
// activity gone) (PLY-407). Real engine and timer on the core fakes.
@Tags(['sleep-timer'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/audio/golpo_audio_handler.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

const _book = 'book';
const _hour = Duration(hours: 1);

void main() {
  late FakeClock clock;
  late FakeAudioBackend backend;
  late PlaybackEngine engine;
  late GolpoAudioHandler handler;
  late SleepTimer timer;

  setUp(() async {
    clock = FakeClock();
    final source = FakeBookSource()
      ..add(
        const PlayableBook(
          id: _book,
          title: 'Dracula',
          author: 'Bram Stoker',
          files: [
            PlayableFile(
              index: 0,
              location: '/books/book/1.mp3',
              duration: _hour,
            ),
          ],
          chapters: [],
        ),
      );
    backend = FakeAudioBackend(clock, durations: {'/books/book/1.mp3': _hour});
    engine = PlaybackEngine(
      backend: backend,
      store: FakePlaybackStore(clock, {_book: 0}),
      source: source,
      clock: clock,
      settings: InMemoryPlaybackSettingsStore(),
    );
    handler = GolpoAudioHandler(
      platform: MediaSessionPlatform.android,
      clock: clock,
    );
    await handler.attach(engine);
    timer = SleepTimer(engine: engine, clock: clock);
    handler.sleepTimer = timer;
  });

  tearDown(() async {
    await timer.dispose();
    await handler.detach();
    await engine.dispose();
  });

  Future<void> advance(Duration by) async {
    for (var i = 0; i < by.inSeconds; i++) {
      clock.advance(const Duration(seconds: 1));
      await pumpEventQueue(times: 2);
    }
  }

  test('the handler holds the timer it runs with the engine', () {
    expect(handler.sleepTimer, same(timer));
  });

  test('a 5 minute timer fades and pauses playback with no UI', () async {
    await engine.load(_book);
    await handler.play();
    await pumpEventQueue();
    timer.startPreset(5);
    await advance(const Duration(minutes: 4));
    expect(engine.state.status, PlaybackStatus.playing);
    await advance(const Duration(minutes: 1, seconds: 1));
    expect(engine.state.status, PlaybackStatus.paused);
    final volumes = [
      for (final c in backend.callsNamed('setVolume')) c.args.single! as double,
    ];
    expect(volumes, contains(0.0));
    expect(backend.volume, 1.0);
    expect(timer.state.status, SleepTimerStatus.expired);
  });

  test('a cancelled timer leaves playback running', () async {
    await engine.load(_book);
    await handler.play();
    await pumpEventQueue();
    timer.startPreset(5);
    await advance(const Duration(minutes: 1));
    timer.cancel();
    await advance(const Duration(minutes: 10));
    expect(engine.state.status, PlaybackStatus.playing);
  });
}
