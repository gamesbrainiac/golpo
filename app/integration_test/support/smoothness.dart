// The measuring part of the journey `plugin-isolation`: was there a gap in the
// sound, were frames dropped? Plain arithmetic over samples, so that
// `app/test/e2e/smoothness_test.dart` can show that it finds what it is for.
//
// SOUND. Each [AudioSample] pairs the player's own position with a monotonic
// clock, read together. While a book plays at speed 1 both move equally; time
// the output had nothing to play is lost for good, because the position does
// not catch up. So the loss is found however late or seldom the samples are
// taken, also when the thread that takes them was itself blocked: it need not
// run off the UI thread. A position proves that the player consumed audio, not
// that anybody heard it.
//
// FRAMES. The time from one finished picture to the next, while something
// moves on the screen all the time. A frame that never came shows as a long
// interval; the engine reports none for it.
//
// Every figure is judged against a CONTROL, the same scene without a runaway
// plugin ([problemsAgainst]): in a debug build no absolute figure means much.
// [judgeRunaways] says which control each runaway is held against.
library;

import 'dart:math';

/// The player at one moment.
final class AudioSample {
  const AudioSample({
    required this.clock,
    required this.position,
    this.underruns = 0,
    this.playing = true,
  });

  /// A monotonic clock, read together with [position].
  final Duration clock;
  final Duration position;

  /// How often the output ran empty so far, as the player counts it.
  final int underruns;
  final bool playing;
}

/// One picture that reached the raster thread's end.
final class FrameSample {
  const FrameSample({
    required this.finished,
    required this.build,
    required this.raster,
  });

  /// When the picture was finished, on the engine's clock.
  final Duration finished;
  final Duration build;
  final Duration raster;

  /// The two threads work side by side: the slower one decides.
  Duration get work => build > raster ? build : raster;
}

/// What was measured over one stretch of time.
final class Smoothness {
  const Smoothness({
    required this.audioLoss,
    required this.underruns,
    required this.alwaysPlaying,
    required this.frames,
    required this.missedShare,
    required this.p90,
    required this.longestInterval,
  });

  /// Measures [audio] and [frames], both in time order, at one frame every
  /// [period]. Throws [StateError] when there is too little to judge: nothing
  /// measured must never read as nothing wrong.
  factory Smoothness.of(
    List<AudioSample> audio,
    List<FrameSample> frames, {
    required Duration period,
  }) {
    if (audio.length < 2) throw StateError('${audio.length} audio samples');
    if (frames.length < 2) throw StateError('${frames.length} frames');
    var loss = Duration.zero;
    Duration? least;
    for (final s in audio) {
      final lag = s.clock - s.position;
      if (least == null || lag < least) least = lag;
      if (lag - least > loss) loss = lag - least;
    }
    var missed = 0;
    var longest = Duration.zero;
    for (var i = 1; i < frames.length; i++) {
      final interval = frames[i].finished - frames[i - 1].finished;
      if (interval > longest) longest = interval;
      missed += max(
        0,
        (interval.inMicroseconds / period.inMicroseconds).round() - 1,
      );
    }
    final work = [for (final f in frames) f.work]..sort();
    return Smoothness(
      audioLoss: loss,
      underruns: audio.last.underruns - audio.first.underruns,
      alwaysPlaying: audio.every((s) => s.playing),
      frames: frames.length,
      missedShare: missed / (missed + frames.length),
      p90: work[(work.length * .9).ceil() - 1],
      longestInterval: longest,
    );
  }

  /// The most the position fell behind the clock.
  final Duration audioLoss;

  /// How often the output ran empty.
  final int underruns;
  final bool alwaysPlaying;
  final int frames;

  /// Frames that never came, as a share of those that should have (0 to 1).
  final double missedShare;

  /// The 90th percentile of [FrameSample.work].
  final Duration p90;

  /// The longest time without a new picture.
  final Duration longestInterval;

  /// The worse figure of two controls: how uneven the scene is by itself.
  Smoothness worse(Smoothness other) => Smoothness(
    audioLoss: _later(audioLoss, other.audioLoss),
    underruns: max(underruns, other.underruns),
    alwaysPlaying: alwaysPlaying && other.alwaysPlaying,
    frames: min(frames, other.frames),
    missedShare: max(missedShare, other.missedShare),
    p90: _later(p90, other.p90),
    longestInterval: _later(longestInterval, other.longestInterval),
  );

  /// The smoother figure of two for the frames, the sound of this one.
  Smoothness _smootherFrames(Smoothness other) => _withFrames(
    min(missedShare, other.missedShare),
    p90 < other.p90 ? p90 : other.p90,
    longestInterval < other.longestInterval
        ? longestInterval
        : other.longestInterval,
  );

  /// This one's sound, and for the frames the worse figure of the two.
  Smoothness _roughenedBy(Smoothness other) => _withFrames(
    max(missedShare, other.missedShare),
    _later(p90, other.p90),
    _later(longestInterval, other.longestInterval),
  );

  Smoothness _withFrames(double missed, Duration p90, Duration longest) =>
      Smoothness(
        audioLoss: audioLoss,
        underruns: underruns,
        alwaysPlaying: alwaysPlaying,
        frames: frames,
        missedShare: missed,
        p90: p90,
        longestInterval: longest,
      );

  /// What no comparison excuses; empty when nothing is.
  List<String> get problemsAnyway => [
    if (missedShare > missedShareLimit)
      'dropped frames: ${_percent(missedShare)}, '
          'never more than ${_percent(missedShareLimit)}',
    if (p90 > frameLimit)
      'slow frames: 90th percentile ${_ms(p90)}, '
          'never more than ${_ms(frameLimit)}',
    if (longestInterval > stallAllowance)
      'frozen screen: ${_ms(longestInterval)} without a picture, '
          'never more than ${_ms(stallAllowance)}',
  ];

  /// What is worse here than in [control] by more than the allowance; empty
  /// when nothing is.
  List<String> problemsAgainst(Smoothness control) => [
    if (audioLoss > control.audioLoss + audioLossAllowance)
      'audio gap: the position fell ${_ms(audioLoss)} behind the clock, '
          '${_ms(control.audioLoss)} in the control',
    if (underruns > control.underruns)
      'audio gap: the output ran empty $underruns times, '
          '${control.underruns} in the control',
    if (!alwaysPlaying) 'the player was not playing all the time',
    if (missedShare > control.missedShare + missedShareAllowance)
      'dropped frames: ${_percent(missedShare)}, '
          '${_percent(control.missedShare)} in the control',
    if (p90 > control.p90 + frameAllowance)
      'slow frames: 90th percentile ${_ms(p90)}, '
          '${_ms(control.p90)} in the control',
    if (longestInterval > control.longestInterval + stallAllowance)
      'frozen screen: ${_ms(longestInterval)} without a picture, '
          '${_ms(control.longestInterval)} in the control',
  ];

  @override
  String toString() =>
      'audio loss ${_ms(audioLoss)}, underruns $underruns; '
      '$frames frames, dropped ${_percent(missedShare)}, '
      'p90 ${_ms(p90)}, longest without a picture ${_ms(longestInterval)}';
}

/// The player reports its position in steps of about 10 ms and the output's
/// own estimate wanders by some tens: a gap below this is not told apart.
const audioLossAllowance = Duration(milliseconds: 100);

/// The plugin-sandbox spec names no figure for frames. These are the ones of
/// the reader's performance journey (one frame at 60 Hz, a stall of 250 ms),
/// used as a DIFFERENCE from the control.
const frameAllowance = Duration(microseconds: 16700);

/// See [frameAllowance].
const stallAllowance = Duration(milliseconds: 250);

/// Five frames in a hundred.
const missedShareAllowance = .05;

/// Half the pictures the display could show. The worst phase without a fault
/// measured on the tablet lost 37.9 %, the one with a fault 96.3 %.
const missedShareLimit = .5;

/// Two frames at 60 Hz. The worst phase without a fault had 14.6 ms, the one
/// with a fault 58.9 ms.
const frameLimit = Duration(microseconds: 33400);

/// What is wrong with [runaways] (by name).
///
/// PROVISIONAL: the plugin-sandbox spec allows a plugin no delay of the frames
/// at all. Holding computing plugins against a busy core is a proposal.
///
/// A plugin may keep one processor core busy until its limit ends it, and on
/// a phone or tablet that alone costs frames, whoever does it. So the frames
/// of a runaway are held against [busyCores], a plain counting isolate
/// without any plugin: what is lost beyond that is lost by work of the app.
/// The smoother of the two counts, so that heat cannot favour the plugin.
/// The runaways named in [waiting] mostly wait for the host: their frames are
/// held against the idle [controls], and so is the sound of every runaway.
/// [Smoothness.problemsAnyway] holds for all of them.
List<String> judgeRunaways(
  Map<String, Smoothness> runaways, {
  required Set<String> waiting,
  required (Smoothness, Smoothness) controls,
  required (Smoothness, Smoothness) busyCores,
}) {
  final idle = controls.$1.worse(controls.$2);
  final busy = idle._roughenedBy(busyCores.$1._smootherFrames(busyCores.$2));
  return [
    for (final MapEntry(:key, :value) in runaways.entries)
      for (final p in {
        ...value.problemsAgainst(waiting.contains(key) ? idle : busy),
        ...value.problemsAnyway,
      })
        '$key: $p',
  ];
}

/// Why a run cannot be judged: two measurements of the same scene, one before
/// and one after the runaways, that differ too much. Empty when it can.
List<String> notComparable(String scene, (Smoothness, Smoothness) measured) => [
  if ((measured.$1.missedShare - measured.$2.missedShare).abs() >
      missedShareAllowance)
    'not comparable: $scene dropped ${_percent(measured.$1.missedShare)} '
        'before and ${_percent(measured.$2.missedShare)} after',
];

/// The usual time between two frames of [frames], for `Smoothness.of`.
Duration usualInterval(List<FrameSample> frames) {
  if (frames.length < 2) throw StateError('${frames.length} frames');
  final all = [
    for (var i = 1; i < frames.length; i++)
      frames[i].finished - frames[i - 1].finished,
  ]..sort();
  return all[all.length ~/ 2];
}

Duration _later(Duration a, Duration b) => a > b ? a : b;
String _ms(Duration d) => '${(d.inMicroseconds / 1000).toStringAsFixed(1)} ms';
String _percent(double share) => '${(share * 100).toStringAsFixed(1)} %';
