// Commands issued while the platform still owes the engine an answer (FND-727):
// a listener who opens a book and pauses at once, or presses anything else
// before the player has loaded or Android has granted the audio focus. Every
// command waits for that answer and then completes; none waits for itself.
@Tags(['playback-engine'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

const _hour = Duration(hours: 1);

PlayableBook _book(String id) => PlayableBook(
  id: id,
  title: id,
  files: [PlayableFile(index: 0, location: '/$id.mp3', duration: _hour)],
  chapters: [
    for (var i = 0; i < 2; i++)
      PlayableChapter(
        index: i,
        title: 'Chapter ${i + 1}',
        start: Duration(minutes: 30 * i),
        end: Duration(minutes: 30 * (i + 1)),
      ),
  ],
);

/// An engine whose player load or audio session answers when [answer] is
/// called.
final class _Rig {
  _Rig({required bool lateLoad}) {
    final books = FakeBookSource()
      ..add(_book('a'))
      ..add(_book('b'));
    backend = FakeAudioBackend(clock, defaultDuration: _hour);
    if (lateLoad) {
      backend.gate = (call) =>
          call.name == 'load' ? _answer.future : Future.value();
    }
    engine = PlaybackEngine(
      backend: backend,
      store: FakePlaybackStore(clock, {
        'a': _hour.inMilliseconds,
        'b': _hour.inMilliseconds,
      }),
      source: books,
      clock: clock,
      settings: InMemoryPlaybackSettingsStore(PlaybackSpeed.of(1)),
      activateSession: () async {
        if (!lateLoad) await _answer.future;
        return true;
      },
    );
    addTearDown(() async {
      if (!_answer.isCompleted) answer();
      await engine.dispose();
      clock.cancelAllTimers();
    });
  }

  final clock = FakeClock();
  final _answer = Completer<void>();
  late final FakeAudioBackend backend;
  late final PlaybackEngine engine;

  void answer() => _answer.complete();
}

final _commands = <String, Future<void> Function(PlaybackEngine)>{
  'pause': (e) => e.pause(),
  'play': (e) => e.play(),
  'seek': (e) => e.seek(const Duration(minutes: 5)),
  'skip forward': (e) => e.skipForward(),
  'skip back': (e) => e.skipBack(),
  'next chapter': (e) => e.nextChapter(),
  'previous chapter': (e) => e.previousChapter(),
  'set speed': (e) => e.setSpeed(1.5),
  'unload (stop)': (e) => e.unload('a'),
  'open another book': (e) => e.load('b'),
};

void main() {
  for (final lateLoad in [true, false]) {
    group(
      lateLoad
          ? 'while the book loads'
          : 'while play waits for the '
                'audio session',
      () {
        for (final MapEntry(key: name, value: command) in _commands.entries) {
          test('$name completes once the platform answers', () async {
            final rig = _Rig(lateLoad: lateLoad);
            final opened = rig.engine.load('a');
            if (!lateLoad) await opened;
            final played = rig.engine.play();
            final done = command(rig.engine);
            await pumpEventQueue();

            rig.answer();
            await Future.wait([opened, played, done]);

            // And the engine takes the next commands.
            final bookId = switch (name) {
              'unload (stop)' => null,
              'open another book' => 'b',
              _ => 'a',
            };
            expect(rig.engine.state.bookId, bookId);
            await rig.engine.pause();
            expect(rig.engine.state.isPlaying, isFalse);
            expect(rig.backend.status.playing, isFalse);
          });
        }
      },
    );
  }
}
