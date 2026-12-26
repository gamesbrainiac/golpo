// Why a journey in simulated time must not reach the platform's audio session
// (FND-727): the platform answers through the real event loop, which a test in
// simulated time only turns inside `runAsync`. On a tablet the `estimate`
// journey asked Android for the audio focus and then only pumped: the answer
// could not arrive, so play, and the pause queued behind it, never ended.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

/// Answers like a platform channel: from the real event loop, soon.
Future<bool> _platformAnswer() {
  final answer = Completer<bool>();
  Zone.root.run(() => Timer(Duration.zero, () => answer.complete(true)));
  return answer.future;
}

void main() {
  testWidgets('no simulated time brings the answer; one real turn does', (
    tester,
  ) async {
    const hour = Duration(hours: 1);
    final clock = FakeClock();
    final backend = FakeAudioBackend(clock, defaultDuration: hour);
    final engine = PlaybackEngine(
      backend: backend,
      store: FakePlaybackStore(clock, {'a': hour.inMilliseconds}),
      source: FakeBookSource()
        ..add(
          const PlayableBook(
            id: 'a',
            title: 'a',
            files: [PlayableFile(index: 0, location: '/a.mp3', duration: hour)],
          ),
        ),
      clock: clock,
      activateSession: _platformAnswer,
    );
    addTearDown(clock.cancelAllTimers);

    var done = false;
    unawaited(engine.load('a'));
    unawaited(engine.play());
    unawaited(engine.pause().whenComplete(() => done = true));
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(done, isFalse, reason: 'the platform had no turn to answer in');
    expect(backend.callsNamed('play'), isEmpty);

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    expect(done, isTrue, reason: 'answered: play, then pause, are through');
    expect(engine.state.isPlaying, isFalse);

    // Here, not in a tear-down: its futures belong to the simulated time.
    unawaited(engine.dispose());
    await tester.pump();
  });
}
