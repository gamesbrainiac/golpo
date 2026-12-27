/// Does the length of the audio chapters say that the text is one chapter
/// off (add-companion-texts task 3.31)?
///
/// An audiobook often just counts on while the text has a chapter 5.5 or an
/// interlude. The titles then leave that text chapter without audio and every
/// later match is one off. The gap check looks only at such gaps and asks one
/// question: do the lengths fit better when the audio counts on from the text
/// chapter that was left out?
///
/// This is the "gap check" of `docs/chapter-length-study.md` ("Methods" and
/// "The smallest useful design"), with the constants chosen there on 88
/// recordings and checked on 84 others. It is good enough to ASK the user, not
/// to move anything: nothing here changes a match.
///
/// One difference to the study's model, where every later chapter moves back
/// by exactly one: here the moved matches are those [ManualShift] gives, so
/// what is measured is what the user gets. For chapters matched by number both
/// are the same.
library;

import 'dart:math' show log, max, min;

import 'align.dart';
import 'manual_shift.dart';
import 'match_store.dart';

/// Taken off every audio chapter for the spoken intro, in seconds.
const double kShiftIntroSeconds = 20;

/// At least this share of a chapter's length is kept when the intro is taken
/// off a very short one.
const double kShiftMinSpokenShare = 0.3;

/// The usual spread of the chapters around the book's pace is taken as at
/// least this (10 percent), so a very even reading does not make small
/// differences look large.
const double kShiftMinSpread = 0.1;

/// Above this spread (25 percent) the lengths say too little.
const double kShiftMaxSpread = 0.25;

/// One chapter's misfit counts at most this much, so one odd chapter cannot
/// decide.
const double kShiftMisfitCap = 5;

/// The moved matches must fit better by more than this. The largest false
/// gain in the study was 6.3.
const double kShiftMinGain = 8;

/// Fewer matched chapters than this say too little.
const int kShiftMinMatched = 8;

/// Turns a median absolute deviation into a standard deviation.
const double _madToSigma = 1.4826;

/// What the lengths say about one place in the book.
class LengthShift {
  /// Creates the result.
  const LengthShift({
    required this.audio,
    required this.text,
    required this.gain,
    required this.spread,
  });

  /// The audio chapter from which the text seems shifted.
  final int audio;

  /// The text chapter the audio seems to read there.
  final int text;

  /// How much better the lengths fit after the correction.
  final double gain;

  /// The usual spread of the chapters around the book's pace, as a logarithm
  /// (0.1 is about 10 percent).
  final double spread;

  /// Whether this is clear enough to ask the user.
  bool get isClear => gain > kShiftMinGain && spread <= kShiftMaxSpread;

  @override
  String toString() =>
      'LengthShift($audio -> $text, gain ${gain.toStringAsFixed(1)}, '
      'spread ${spread.toStringAsFixed(3)})';
}

/// Whether the stored matches alone allow the check: enough automatic
/// matches, none set by the user, and a text chapter left out before a later
/// match. Cheap; no lengths and no titles are looked at.
bool mayHaveLengthShift(StoredMatches stored) {
  final meta = stored.meta;
  if (meta == null || meta.noChapters || meta.overLimit) return false;
  if (stored.manualRows.isNotEmpty) return false;
  final matched = [for (final r in stored.rows) ?r.text];
  if (matched.length < kShiftMinMatched) return false;
  return matched.last >= matched.length;
}

/// The correction the chapter lengths suggest for [stored], or null when they
/// suggest none or the book is one the check must skip: see
/// [measureLengthShift].
LengthShift? findLengthShift({
  required StoredMatches stored,
  required List<Duration?> audioLengths,
  required List<int> textWords,
}) {
  final best = measureLengthShift(
    stored: stored,
    audioLengths: audioLengths,
    textWords: textWords,
  );
  return best != null && best.isClear ? best : null;
}

/// The best place for a correction with its gain, clear or not, or null when
/// the book is skipped: fewer than [kShiftMinMatched] matched chapters, a
/// match set by the user, a title that is a range ("Chapters 1-3"), an audio
/// chapter of unknown length, no word counts, or no text chapter left out.
///
/// [audioLengths] has one entry per audio chapter (null: unknown), [textWords]
/// the counted words of every text chapter.
LengthShift? measureLengthShift({
  required StoredMatches stored,
  required List<Duration?> audioLengths,
  required List<int> textWords,
}) {
  final meta = stored.meta;
  if (meta == null || !mayHaveLengthShift(stored)) return null;
  final n = stored.rows.length;
  if (audioLengths.length != n || meta.audioTitles.length != n) return null;
  if (textWords.length != meta.textTitles.length) return null;

  final spoken = List<double>.filled(n, 0); // logarithms
  for (var i = 0; i < n; i++) {
    final length = audioLengths[i];
    if (length == null || length <= Duration.zero) return null;
    final s = length.inMicroseconds / Duration.microsecondsPerSecond;
    spoken[i] = log(max(s - kShiftIntroSeconds, kShiftMinSpokenShare * s));
  }
  final words = [
    for (final w in textWords) w > 0 ? log(w) : double.nan, // no words
  ];

  final rule = ManualShift(
    meta.audioTitles,
    meta.textTitles,
    ChapterAlignment(
      audioCount: n,
      textCount: words.length,
      pairs: [
        for (final r in stored.rows)
          if (r.text case final t?)
            AlignedPair(
              audio: r.audio,
              text: t,
              confidence: r.confidence,
              uncertain: r.uncertain,
            ),
      ],
      orderOnly: meta.orderOnly,
    ),
  );
  if (rule.hasRangeTitle) return null;

  final today = [for (final r in stored.rows) r.text];
  // Only chapters with a match today count: a left-over audio chapter that
  // finds a text chapter would give the shift free points.
  final counted = [
    for (var i = 0; i < n; i++)
      if (today[i] case final t? when !words[t].isNaN) i,
  ];
  if (counted.length < kShiftMinMatched) return null;
  final paceToday = _pace(spoken, words, today);

  double total(List<int?> matches, double pace, double spread) {
    var sum = 0.0;
    for (final i in counted) {
      final t = matches[i];
      sum += t == null || words[t].isNaN
          ? kShiftMisfitCap
          : min(kShiftMisfitCap, (spoken[i] + pace - words[t]).abs() / spread);
    }
    return sum;
  }

  LengthShift? best;
  for (final (audio, text) in _gaps(today, rule)) {
    final moved = List<int?>.filled(n, null);
    for (final p in rule.align({audio: text}).pairs) {
      moved[p.audio] = p.text;
    }
    final pace = _pace(spoken, words, moved);
    final spread = _spread(spoken, words, moved, pace);
    // Today's matches may keep their own pace: whichever suits them better.
    final before = min(
      total(today, paceToday, spread),
      total(today, pace, spread),
    );
    final gain = before - total(moved, pace, spread);
    if (best == null || gain > best.gain) {
      best = LengthShift(audio: audio, text: text, gain: gain, spread: spread);
    }
  }
  return best;
}

/// Every audio chapter whose match leaves text chapters out before it, with
/// the one of those it would read if the audio counted on: the last one that
/// is a chapter of the story, else the last one.
List<(int, int)> _gaps(List<int?> today, ManualShift rule) {
  final gaps = <(int, int)>[];
  var last = -1;
  for (var i = 0; i < today.length; i++) {
    final t = today[i];
    if (t == null) continue;
    if (t > last + 1) {
      var left = t - 1;
      while (left > last && rule.isTextAside(left)) {
        left--;
      }
      gaps.add((i, left > last ? left : t - 1));
    }
    last = t;
  }
  return gaps;
}

/// The book's pace: the median of words per spoken second, as a logarithm.
double _pace(List<double> spoken, List<double> words, List<int?> matches) =>
    _median([
      for (var i = 0; i < matches.length; i++)
        if (matches[i] case final t? when !words[t].isNaN) words[t] - spoken[i],
    ]);

/// The usual distance of a chapter from [pace], at least [kShiftMinSpread].
double _spread(
  List<double> spoken,
  List<double> words,
  List<int?> matches,
  double pace,
) => max(
  kShiftMinSpread,
  _madToSigma *
      _median([
        for (var i = 0; i < matches.length; i++)
          if (matches[i] case final t? when !words[t].isNaN)
            (spoken[i] + pace - words[t]).abs(),
      ]),
);

double _median(List<double> values) {
  if (values.isEmpty) return 0;
  values.sort();
  final mid = values.length ~/ 2;
  return values.length.isOdd
      ? values[mid]
      : (values[mid - 1] + values[mid]) / 2;
}
