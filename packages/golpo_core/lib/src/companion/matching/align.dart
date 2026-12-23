/// Monotonic chapter alignment (add-companion-texts D8, steps 4 and 5): the
/// best order-preserving, one-to-one pairing of audio chapters with text
/// chapters, found by dynamic programming over the pair scores.
library;

import 'dart:typed_data';

import 'matter.dart';
import 'normalise.dart';
import 'score.dart';

/// Penalty for every chapter, on either side, that is left unmatched (an
/// extra front-matter chapter, a missing chapter in the middle). Chosen: with
/// it a skipped chapter costs less than any weak pair gains, but a single
/// coincidence cannot pay for jumping over several chapters. Design D8 asks
/// for a gap penalty and gives no value.
const double kGapPenalty = 0.15;

/// Most chapters either side may hold. More than this skips scoring (the
/// matrix would be too large for untrusted input) and falls back to order
/// only, with every pair marked uncertain. Chosen; the 500 by 500 target of
/// the spec is well inside.
const int kMaxAlignChapters = 1000;

/// Confidence of a pair made by the over-limit fallback (always uncertain).
/// Chosen.
const double kOverLimitScore = 0.5;

/// Version of the alignment algorithm (scoring, gap penalty, order-only rule).
/// Part of the fingerprint of stored matches: bump it whenever a change here
/// can alter a result, so every book is re-matched once (add-companion-texts
/// task 3.7). Manual rows are kept across the re-match. 2: chapter-type
/// words stave and canto, "Chapters 4-5" ranges, name containment (TXT-327).
/// 3: a Roman numeral after a dash at the end of a named title is a part
/// number, not a name word (TXT-231).
const int kAlignAlgorithmVersion = 3;

/// Score given to a fixed (manual) pair inside the dynamic programme: far
/// above anything the other pairs can add up to.
const double _anchorScore = 1e6;

/// Two totals closer than this are a tie (ties prefer matching, then
/// skipping an audio chapter, then skipping a text chapter).
const double _tie = 1e-9;

/// One audio chapter matched to one text chapter.
class AlignedPair {
  /// Creates a pair.
  const AlignedPair({
    required this.audio,
    required this.text,
    required this.confidence,
    required this.uncertain,
  });

  /// Position of the audio chapter in the audio list.
  final int audio;

  /// Position of the text chapter in the text list.
  final int text;

  /// Pair score in [0, 1]; the order-only fallback gives [kOrderOnlyScore].
  final double confidence;

  /// Whether the match needs checking: score below [kUncertainBelow], or
  /// both neighbouring matches sit at another offset than this one.
  final bool uncertain;

  @override
  bool operator ==(Object other) =>
      other is AlignedPair &&
      other.audio == audio &&
      other.text == text &&
      other.confidence == confidence &&
      other.uncertain == uncertain;

  @override
  int get hashCode => Object.hash(audio, text, confidence, uncertain);

  @override
  String toString() =>
      'AlignedPair($audio -> $text, $confidence${uncertain ? ', uncertain' : ''})';
}

/// "N of M audio chapters matched" and what goes with it.
class AlignmentSummary {
  /// Creates a summary.
  const AlignmentSummary({
    required this.matched,
    required this.total,
    required this.toCheck,
    required this.orderOnly,
  });

  /// Audio chapters with a text chapter.
  final int matched;

  /// All audio chapters (opening credits included).
  final int total;

  /// Matches that are uncertain.
  final int toCheck;

  /// Whether matching used order only.
  final bool orderOnly;

  /// The sentence the card shows and a screen reader reads.
  String get text =>
      '$matched of $total audio chapters matched'
      '${toCheck > 0 ? ', $toCheck to check' : ''}';

  @override
  String toString() => text;
}

/// The result of [alignChapters].
class ChapterAlignment {
  /// Creates an alignment of [audioCount] audio and [textCount] text chapters.
  ChapterAlignment({
    required this.audioCount,
    required this.textCount,
    required List<AlignedPair> pairs,
    this.orderOnly = false,
    this.overLimit = false,
    this.noChapters = false,
  }) : pairs = List.unmodifiable(pairs);

  /// Number of audio chapters.
  final int audioCount;

  /// Number of text chapters.
  final int textCount;

  /// The matched pairs, increasing in both positions.
  final List<AlignedPair> pairs;

  /// Matching used order only (titles carried no usable signal).
  final bool orderOnly;

  /// An input list was longer than [kMaxAlignChapters]; order only was used.
  final bool overLimit;

  /// The audiobook is one file without chapters; nothing was matched.
  final bool noChapters;

  /// The text chapter matched to audio chapter [audio], or null.
  int? textFor(int audio) {
    for (final p in pairs) {
      if (p.audio == audio) return p.text;
    }
    return null;
  }

  /// The pair of audio chapter [audio], or null when it is unmatched.
  AlignedPair? pairFor(int audio) {
    for (final p in pairs) {
      if (p.audio == audio) return p;
    }
    return null;
  }

  /// Positions of the text chapters no audio chapter maps to.
  List<int> get unmatchedText {
    final used = {for (final p in pairs) p.text};
    return [
      for (var j = 0; j < textCount; j++)
        if (!used.contains(j)) j,
    ];
  }

  /// The match summary.
  AlignmentSummary get summary => AlignmentSummary(
    matched: pairs.length,
    total: audioCount,
    toCheck: pairs.where((p) => p.uncertain).length,
    orderOnly: orderOnly,
  );

  @override
  bool operator ==(Object other) =>
      other is ChapterAlignment &&
      other.audioCount == audioCount &&
      other.textCount == textCount &&
      other.orderOnly == orderOnly &&
      other.overLimit == overLimit &&
      other.noChapters == noChapters &&
      _samePairs(other.pairs, pairs);

  @override
  int get hashCode =>
      Object.hash(audioCount, textCount, orderOnly, Object.hashAll(pairs));

  @override
  String toString() => 'ChapterAlignment(${summary.text}, $pairs)';
}

bool _samePairs(List<AlignedPair> a, List<AlignedPair> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Matches [audioTitles] to [textTitles], in document order.
///
/// Deterministic: no clock, no randomness. The match is strictly monotonic
/// (no crossings) and one-to-one: a text chapter serves at most one audio
/// chapter and the other way round (design D8 and the spec say "at most one"
/// each way). Maximises the sum of pair scores minus [kGapPenalty] per
/// unmatched chapter; among equal totals it prefers matching the earlier
/// chapters, then leaving an audio chapter unmatched rather than a text one.
///
/// When no body pair scores above [kOrderOnlyCeiling], both sides hold the
/// same number of body (non front and back matter) chapters and no pair at
/// the same body rank has contradicting numbers, the body chapters are paired
/// by rank and [ChapterAlignment.orderOnly] is set.
///
/// [singleFileWithoutChapters] is for a one-file audiobook without chapter
/// metadata: nothing is matched and [ChapterAlignment.noChapters] is set.
///
/// [fixed] holds the user's manual rows as anchors: audio index to text
/// index, or to null for "No match". A fixed audio chapter and a fixed text
/// chapter are never used by an automatic pair. Fixed pairs that keep both
/// positions increasing (taken in audio order, a pair that crosses an earlier
/// one is skipped) are forced into the result with confidence 1 and not
/// uncertain, and the other pairs are aligned around them. Out-of-range
/// entries are ignored. The default (no [fixed]) behaves as before. In the
/// over-limit fallback the fixed pairs are added without the monotonic
/// check.
ChapterAlignment alignChapters(
  List<String> audioTitles,
  List<String> textTitles, {
  bool singleFileWithoutChapters = false,
  Map<int, int?> fixed = const {},
}) {
  final n = audioTitles.length;
  final m = textTitles.length;
  if (singleFileWithoutChapters) {
    return ChapterAlignment(
      audioCount: n,
      textCount: m,
      pairs: const [],
      noChapters: true,
    );
  }
  if (n == 0 || m == 0) {
    return ChapterAlignment(audioCount: n, textCount: m, pairs: const []);
  }
  if (n > kMaxAlignChapters || m > kMaxAlignChapters) {
    final k = (n < m ? n : m) < kMaxAlignChapters
        ? (n < m ? n : m)
        : kMaxAlignChapters;
    final fixedAudio = {
      for (final e in fixed.entries)
        if (e.key >= 0 && e.key < n && (e.value == null || e.value! < m))
          e.key: e.value,
    };
    final fixedText = {for (final t in fixedAudio.values) ?t};
    final fallback = [
      for (var i = 0; i < k; i++)
        if (!fixedAudio.containsKey(i) && !fixedText.contains(i))
          AlignedPair(
            audio: i,
            text: i,
            confidence: kOverLimitScore,
            uncertain: true,
          ),
      for (final e in fixedAudio.entries)
        if (e.value != null)
          AlignedPair(
            audio: e.key,
            text: e.value!,
            confidence: 1,
            uncertain: false,
          ),
    ]..sort((a, b) => a.audio.compareTo(b.audio));
    return ChapterAlignment(
      audioCount: n,
      textCount: m,
      pairs: fallback,
      orderOnly: true,
      overLimit: true,
    );
  }

  final audio = _prepare(audioTitles);
  final text = _prepare(textTitles);
  final score = Float64List(n * m);
  final audioBody = [
    for (var i = 0; i < n; i++)
      if (!audio[i].matter.isMatter) i,
  ];
  final textBody = [
    for (var j = 0; j < m; j++)
      if (!text[j].matter.isMatter) j,
  ];
  var bodyMax = 0.0;
  for (var i = 0; i < n; i++) {
    final a = audio[i];
    for (var j = 0; j < m; j++) {
      final p = scorePair(a, text[j]);
      score[i * m + j] = p.allowed ? p.score : -1;
      if (!a.matter.isMatter && !text[j].matter.isMatter && p.score > bodyMax) {
        bodyMax = p.score;
      }
    }
  }

  var orderOnly = false;
  if (audioBody.isNotEmpty &&
      audioBody.length == textBody.length &&
      bodyMax <= kOrderOnlyCeiling) {
    orderOnly = true;
    for (var k = 0; k < audioBody.length; k++) {
      final p = scorePair(audio[audioBody[k]], text[textBody[k]]);
      if (p.evidence == PairEvidence.conflict) {
        orderOnly = false;
        break;
      }
    }
  }
  if (orderOnly) {
    for (final i in audioBody) {
      for (final j in textBody) {
        score[i * m + j] = -1;
      }
    }
    for (var k = 0; k < audioBody.length; k++) {
      score[audioBody[k] * m + textBody[k]] = kOrderOnlyScore;
    }
  }

  // Manual rows: their chapters are out of the automatic pool; the chain of
  // consistent ones is forced.
  final anchors = <int, int>{};
  if (fixed.isNotEmpty) {
    final inRange = {
      for (final e in fixed.entries)
        if (e.key >= 0 && e.key < n && (e.value == null || e.value! < m))
          e.key: e.value,
    };
    final audios = inRange.keys.toList()..sort();
    var lastText = -1;
    for (final i in audios) {
      final j = inRange[i];
      for (var c = 0; c < m; c++) {
        score[i * m + c] = -1;
      }
      if (j == null) continue;
      for (var r = 0; r < n; r++) {
        score[r * m + j] = -1;
      }
      if (j > lastText) {
        anchors[i] = j;
        lastText = j;
      }
    }
    for (final e in anchors.entries) {
      score[e.key * m + e.value] = _anchorScore;
    }
  }

  // best[i][j]: best total for audio[i..] against text[j..].
  final w = m + 1;
  final best = Float64List((n + 1) * w);
  for (var j = m - 1; j >= 0; j--) {
    best[n * w + j] = -kGapPenalty * (m - j);
  }
  for (var i = n - 1; i >= 0; i--) {
    best[i * w + m] = -kGapPenalty * (n - i);
    for (var j = m - 1; j >= 0; j--) {
      final skipAudio = best[(i + 1) * w + j] - kGapPenalty;
      final skipText = best[i * w + j + 1] - kGapPenalty;
      var v = skipAudio > skipText ? skipAudio : skipText;
      final s = score[i * m + j];
      if (s >= 0) {
        final matched = s + best[(i + 1) * w + j + 1];
        if (matched > v) v = matched;
      }
      best[i * w + j] = v;
    }
  }

  final matches = <(int, int, double)>[];
  var i = 0;
  var j = 0;
  while (i < n && j < m) {
    final here = best[i * w + j];
    final s = score[i * m + j];
    if (s >= 0 && (s + best[(i + 1) * w + j + 1]) >= here - _tie) {
      matches.add((i, j, anchors[i] == j ? 1.0 : s));
      i++;
      j++;
    } else if (best[(i + 1) * w + j] - kGapPenalty >= here - _tie) {
      i++;
    } else {
      j++;
    }
  }

  final pairs = <AlignedPair>[];
  for (var k = 0; k < matches.length; k++) {
    final (ai, tj, s) = matches[k];
    final offset = tj - ai;
    final isolated =
        k > 0 &&
        k + 1 < matches.length &&
        matches[k - 1].$2 - matches[k - 1].$1 != offset &&
        matches[k + 1].$2 - matches[k + 1].$1 != offset;
    pairs.add(
      AlignedPair(
        audio: ai,
        text: tj,
        confidence: s,
        uncertain: anchors[ai] != tj && (s < kUncertainBelow || isolated),
      ),
    );
  }
  return ChapterAlignment(
    audioCount: n,
    textCount: m,
    pairs: pairs,
    orderOnly: orderOnly,
  );
}

List<ScoredTitle> _prepare(List<String> titles) {
  final normalised = normaliseChapterTitles(titles);
  final matter = classifyMatterAll(normalised);
  return [
    for (var i = 0; i < titles.length; i++)
      ScoredTitle(normalised[i], matter[i]),
  ];
}
