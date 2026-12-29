// The measuring of the journey "companion-text-faults" finds a gap, a jump, an
// empty output and a call to the player when there is one, and nothing when
// there is none.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/smoothness.dart' show AudioSample;
import '../../integration_test/support/sound_watch.dart';

/// Five seconds sampled every 100 ms; from 2 s on the position is [moved].
List<AudioSample> _sound({
  int moved = 0,
  int underruns = 0,
  bool playing = true,
}) => [
  for (var t = 0; t <= 5000; t += 100)
    AudioSample(
      clock: Duration(milliseconds: 70000 + t),
      position: Duration(milliseconds: 1000 + t + (t >= 2000 ? moved : 0)),
      underruns: t >= 2000 ? underruns : 0,
      playing: playing || t != 2000,
    ),
];

void main() {
  test('a sound that goes on has no problem', () {
    final report = SoundReport(_sound());
    expect(report.problems, isEmpty);
    expect(report.length, const Duration(seconds: 5));
    expect(SoundReport(_sound(moved: -90)).problems, isEmpty);
  });

  test('a gap and a jump are seen, whichever way', () {
    expect(SoundReport(_sound(moved: -150)).problems, hasLength(1));
    expect(SoundReport(_sound(moved: 150)).problems, hasLength(1));
  });

  test('an empty output, a silent player, a call and a state are seen', () {
    expect(SoundReport(_sound(underruns: 1)).problems, hasLength(1));
    expect(SoundReport(_sound(playing: false)).problems, hasLength(1));
    expect(SoundReport(_sound(), calls: ['seek']).problems, [
      'the player was told: seek',
    ]);
    expect(SoundReport(_sound(), states: ['paused']).problems, [
      'the app was paused',
    ]);
  });

  test('too little to judge is an error, not a pass', () {
    expect(() => SoundReport(const []), throwsStateError);
    expect(() => SoundReport(_sound().take(8).toList()), throwsStateError);
  });
}
