// The measuring code of the device journey "plugin-isolation" finds a gap and
// dropped frames when there are some, and none when there are none.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/smoothness.dart';

Duration _ms(num ms) => Duration(microseconds: (ms * 1000).round());

/// Ten seconds of a player sampled every 100 ms. It is silent from 3 s on for
/// [gap]; nobody samples from 3 s on for [blind].
List<AudioSample> _audio({
  Duration gap = Duration.zero,
  Duration blind = Duration.zero,
  int underruns = 0,
}) => [
  for (var t = 0; t <= 10000; t += 100)
    if (t <= 3000 || t >= 3000 + blind.inMilliseconds)
      AudioSample(
        clock: _ms(500000 + t),
        position: _ms(
          t <= 3000
              ? t
              : t <= 3000 + gap.inMilliseconds
              ? 3000
              : t - gap.inMilliseconds,
        ),
        underruns: t > 3000 ? underruns : 0,
      ),
];

/// Ten seconds at 60 Hz, except that nothing is finished from 3 s on for
/// [freeze] and every [dropEvery]th frame never comes.
List<FrameSample> _frames({
  Duration freeze = Duration.zero,
  int dropEvery = 1 << 30,
  Duration work = const Duration(milliseconds: 5),
}) => [
  for (var i = 0; i < 600; i++)
    if ((i + 1) % dropEvery != 0 &&
        (i <= 180 || i * 16.7 >= 180 * 16.7 + freeze.inMilliseconds))
      FrameSample(
        finished: _ms(i * 16.7),
        build: work,
        raster: const Duration(milliseconds: 2),
      ),
];

Smoothness _measure({List<AudioSample>? audio, List<FrameSample>? frames}) =>
    Smoothness.of(audio ?? _audio(), frames ?? _frames(), period: _ms(16.7));

void main() {
  final control = _measure();

  test('an even run is no worse than its control', () {
    expect(control.audioLoss, Duration.zero);
    expect(control.missedShare, 0);
    expect(control.longestInterval, _ms(16.7));
    expect(_measure().problemsAgainst(control), isEmpty);
  });

  group('sound:', () {
    test('a gap is found with its length', () {
      final run = _measure(audio: _audio(gap: _ms(400)));
      expect(run.audioLoss, _ms(400));
      expect(run.problemsAgainst(control).single, startsWith('audio gap'));
    });

    test('also when nobody could sample during it', () {
      final run = _measure(
        audio: _audio(gap: _ms(400), blind: _ms(900)),
      );
      expect(run.audioLoss, _ms(400));
    });

    test('late samples alone are no gap', () {
      final run = _measure(audio: _audio(blind: _ms(2000)));
      expect(run.audioLoss, Duration.zero);
    });

    test('below the resolution only the count of empty outputs tells', () {
      final gap = _ms(60);
      expect(
        _measure(audio: _audio(gap: gap)).problemsAgainst(control),
        isEmpty,
      );
      expect(
        _measure(audio: _audio(gap: gap, underruns: 1))
            .problemsAgainst(control)
            .single,
        contains('ran empty 1 times'),
      );
    });

    test('a paused player is a problem', () {
      final audio = _audio()
        ..add(
          AudioSample(clock: _ms(510100), position: _ms(10100), playing: false),
        );
      expect(_measure(audio: audio).problemsAgainst(control), [
        'the player was not playing all the time',
      ]);
    });
  });

  group('frames:', () {
    test('a frozen screen is found with its length', () {
      final run = _measure(frames: _frames(freeze: _ms(600)));
      expect(run.longestInterval.inMilliseconds, closeTo(600, 17));
      expect(
        run.problemsAgainst(control),
        contains(startsWith('frozen screen')),
      );
    });

    test('scattered dropped frames are found', () {
      final run = _measure(frames: _frames(dropEvery: 10));
      expect(run.missedShare, closeTo(.1, .005));
      expect(run.problemsAgainst(control).single, startsWith('dropped frames'));
    });

    test('slow frames are found', () {
      expect(
        _measure(frames: _frames(work: _ms(40)))
            .problemsAgainst(control)
            .single,
        startsWith('slow frames'),
      );
    });

    test('what the control does too is not held against the run', () {
      final rough = _measure(frames: _frames(freeze: _ms(600), dropEvery: 5));
      expect(rough.problemsAgainst(rough), isEmpty);
      expect(rough.problemsAgainst(control.worse(rough)), isEmpty);
    });
  });

  test('nothing measured is an error, never a pass', () {
    expect(() => _measure(audio: []), throwsStateError);
    expect(() => _measure(frames: []), throwsStateError);
    expect(() => usualInterval([]), throwsStateError);
  });

  test('the usual interval ignores the odd long one', () {
    expect(usualInterval(_frames(freeze: _ms(600))), _ms(16.7));
  });
}
