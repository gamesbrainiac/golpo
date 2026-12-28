import 'dart:typed_data';

import '../ingest/limits.dart';
import '../link/link_types.dart' show TextCorrectionPoint;
import 'word_index.dart';

/// Why a chapter has no estimate (add-companion-texts D16, task 3.17).
enum NoEstimateReason {
  /// The matched text chapter has no counted words (a title page, an image
  /// chapter, only front or back matter): there is nothing to point at.
  noWords,

  /// The audio chapter's duration is zero, negative or unknown.
  noDuration,

  /// A very short chapter (under 30 seconds or 100 counted words, task 3.19):
  /// the reader shows the chapter start and never scrolls inside it.
  veryShort,

  /// The audio chapter has no matched text chapter (set by the façade).
  unmatched,

  /// The text's word index is not available (set by the façade).
  noIndex,

  /// A one-file audiobook without chapters whose whole-book switch is off
  /// (set by the façade).
  wholeBookOff,
}

/// The word that audio position [positionMs] of a chapter of [durationMs]
/// maps to, 1-based, among [totalWords] counted words: `max(1, ceil(f *
/// totalWords))` with `f = positionMs / durationMs` clamped to `[0, 1]`.
///
/// Integer maths only: `positionMs * totalWords` stays below 2^63 for any
/// real chapter (a 24 hour chapter is 8.64e7 ms, so up to 1e11 words), and the
/// ceiling is the exact integer one, so there is no floating-point drift at
/// 100,000 words and nine hours. Returns 0 when there is nothing to map
/// ([totalWords] or [durationMs] not positive).
///
/// Exposed on its own because the whole-book estimate (task 3.19) is the same
/// rule over `WordIndex.bodyWords`.
int proportionalWord(int positionMs, int durationMs, int totalWords) {
  if (totalWords <= 0 || durationMs <= 0) return 0;
  if (positionMs <= 0) return 1;
  if (positionMs >= durationMs) return totalWords;
  final word = (positionMs * totalWords + durationMs - 1) ~/ durationMs;
  return word < 1 ? 1 : word;
}

/// The estimate of one audio position: where the text is, never a claim of
/// alignment.
final class PositionEstimate {
  /// An estimate.
  const PositionEstimate({
    required this.word,
    required this.block,
    required this.blockFraction,
  });

  /// The counted word, 1-based, in `1..totalWords`.
  final int word;

  /// The block of the chapter's full block list that holds [word] (front and
  /// back matter blocks keep their places; the block is never a zero-word one).
  final int block;

  /// How far through [block] the position is, in `[0, 1]`.
  final double blockFraction;

  @override
  bool operator ==(Object other) =>
      other is PositionEstimate &&
      other.word == word &&
      other.block == block &&
      other.blockFraction == blockFraction;

  @override
  int get hashCode => Object.hash(word, block, blockFraction);

  @override
  String toString() => 'PositionEstimate(word $word, block $block)';
}

/// The map between audio time and counted words inside ONE matched chapter,
/// and its inverse (add-companion-texts D16).
///
/// The map is a list of anchors, pairs `(audio ms, counted words before that
/// moment)`, increasing in both (only the end may repeat the last word);
/// between two anchors the word offset is linear in audio time. A proportional map has exactly two anchors, the chapter
/// start `(0, 0)` and its end `(durationMs, totalWords)`; [withCorrections]
/// puts the user's correction points between them. [wordAt], [blockAt],
/// [estimate] and [msOfBlock] are the same for both.
///
/// Inputs are positions in the media's own time (chapter-relative, in
/// milliseconds), never wall-clock time or playback speed, so the speed
/// cannot matter by construction. The hot methods ([wordAt], [blockAt],
/// [msOfBlock]) allocate nothing and take O(log n) in the segment count plus
/// the block count.
final class PositionMap {
  PositionMap._(
    this._chapter,
    this.durationMs,
    this._anchorMs,
    this._anchorWords,
    this.noEstimate,
    this.correctionAnchors,
  );

  /// The proportional map of [chapter] over an audio chapter of [durationMs].
  ///
  /// When the chapter has no counted words or the duration is not positive
  /// the map has no estimate: see [noEstimate]. Never applies the very short
  /// chapter rule (see [PositionMap.withCorrections]).
  factory PositionMap.proportional({
    required BlockWordSpace chapter,
    required int durationMs,
  }) {
    final NoEstimateReason? reason;
    if (chapter.totalWords <= 0) {
      reason = NoEstimateReason.noWords;
    } else if (durationMs <= 0) {
      reason = NoEstimateReason.noDuration;
    } else {
      reason = null;
    }
    return PositionMap._(
      chapter,
      reason == null ? durationMs : 0,
      Int64List.fromList([0, if (reason == null) durationMs]),
      Int64List.fromList([0, if (reason == null) chapter.totalWords]),
      reason,
      0,
    );
  }

  /// The map of [chapter] over an audio chapter of [durationMs], passing
  /// through the user's correction [points] (add-companion-texts task 3.19).
  ///
  /// A stored point `(audioMs, word)` becomes the anchor `(audioMs, word)`:
  /// at that moment `word` words have been narrated, so [wordAt] there is the
  /// point's word and the marker is on its block. Between anchors the word
  /// offset is linear, with the proportional map's integer rule. Points are
  /// sanitised, never trusted and never a reason to throw: they are sorted by
  /// audio position and kept only when strictly increasing in audio and word
  /// after the last kept one and strictly inside the chapter (audio in
  /// `(0, durationMs)`, word in `[1, totalWords]`). A point at the last word
  /// counts: the text is over there, and the estimate stays on that word for
  /// the rest of the audio (music, or notes nobody reads). With no usable
  /// point the map is exactly [PositionMap.proportional]'s.
  ///
  /// With [veryShortRule] (default) a chapter under
  /// [CompanionTextLimits.veryShortChapterMs] or under
  /// [CompanionTextLimits.veryShortChapterWords] counted words gets
  /// [NoEstimateReason.veryShort]; the whole-book estimate turns it off.
  factory PositionMap.withCorrections({
    required BlockWordSpace chapter,
    required int durationMs,
    Iterable<TextCorrectionPoint> points = const [],
    bool veryShortRule = true,
  }) {
    final base = PositionMap.proportional(
      chapter: chapter,
      durationMs: durationMs,
    );
    if (!base.hasEstimate) return base;
    if (veryShortRule &&
        (durationMs < CompanionTextLimits.veryShortChapterMs ||
            chapter.totalWords < CompanionTextLimits.veryShortChapterWords)) {
      return PositionMap._(
        chapter,
        0,
        base._anchorMs,
        base._anchorWords,
        NoEstimateReason.veryShort,
        0,
      );
    }
    final sorted = [...points]
      ..sort((a, b) {
        final byMs = a.audioMs.compareTo(b.audioMs);
        return byMs != 0 ? byMs : a.wordOffset.compareTo(b.wordOffset);
      });
    final ms = <int>[0];
    final words = <int>[0];
    final total = chapter.totalWords;
    for (final p in sorted) {
      if (p.audioMs <= ms.last || p.audioMs >= durationMs) continue;
      if (p.wordOffset <= words.last || p.wordOffset > total) continue;
      ms.add(p.audioMs);
      words.add(p.wordOffset);
    }
    final kept = ms.length - 1;
    if (kept == 0) return base;
    ms.add(durationMs);
    words.add(total);
    return PositionMap._(
      chapter,
      durationMs,
      Int64List.fromList(ms),
      Int64List.fromList(words),
      null,
      kept,
    );
  }

  final BlockWordSpace _chapter;

  // Anchors, strictly increasing in both; only the chapter's end may repeat the
  // last word of the anchor before it. Never fewer than two when [noEstimate]
  // is null.
  final Int64List _anchorMs;
  final Int64List _anchorWords;

  /// The audio chapter's duration in ms (0 when there is no estimate).
  final int durationMs;

  /// Why there is no estimate, or null when there is one. A chapter without an
  /// estimate must show its start and never be scrolled.
  final NoEstimateReason? noEstimate;

  /// How many correction points the anchors include (0 for the proportional
  /// map).
  final int correctionAnchors;

  /// Whether this chapter can be estimated.
  bool get hasEstimate => noEstimate == null;

  /// The counted words of the chapter.
  int get totalWords => _chapter.totalWords;

  // The segment [i, i+1] holding [ms]: the last anchor at or before it, but
  // never the last anchor itself.
  int _segmentOfMs(int ms) {
    var lo = 0;
    var hi = _anchorMs.length - 2;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_anchorMs[mid] <= ms) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  // The segment whose word range holds word offset [offset] (words before the
  // point, 0..total), same convention.
  int _segmentOfOffset(int offset) {
    var lo = 0;
    var hi = _anchorWords.length - 2;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_anchorWords[mid] <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// The counted word (1-based) at [positionMs], or 0 when there is no
  /// estimate. A position before the start gives word 1 and one past the end
  /// gives the last word. Allocation free.
  int wordAt(int positionMs) {
    if (noEstimate != null) return 0;
    final ms = positionMs < 0
        ? 0
        : positionMs > durationMs
        ? durationMs
        : positionMs;
    final s = _segmentOfMs(ms);
    final t0 = _anchorMs[s];
    final w0 = _anchorWords[s];
    final dt = _anchorMs[s + 1] - t0;
    final dw = _anchorWords[s + 1] - w0;
    // offset = w0 + (ms - t0) * dw / dt, rounded up.
    final offset = w0 + ((ms - t0) * dw + dt - 1) ~/ dt;
    if (offset < 1) return 1;
    return offset > _chapter.totalWords ? _chapter.totalWords : offset;
  }

  /// How many counted words pass in a millisecond of audio at [positionMs]:
  /// the slope of the map there. 0 when there is no estimate and at or after
  /// the end of the chapter.
  double paceAt(int positionMs) {
    if (noEstimate != null || positionMs >= durationMs) return 0;
    final s = _segmentOfMs(positionMs < 0 ? 0 : positionMs);
    return (_anchorWords[s + 1] - _anchorWords[s]) /
        (_anchorMs[s + 1] - _anchorMs[s]);
  }

  /// The block (of the chapter's full block list) at [positionMs], or -1 when
  /// there is no estimate. Allocation free.
  int blockAt(int positionMs) {
    if (noEstimate == NoEstimateReason.veryShort) return 0;
    final word = wordAt(positionMs);
    if (word == 0) return -1;
    return _chapter.blockOfWord(word) ?? -1;
  }

  /// The estimate at [positionMs], or null when there is no estimate.
  PositionEstimate? estimate(int positionMs) {
    final word = wordAt(positionMs);
    if (word == 0) return null;
    final block = _chapter.blockOfWord(word)!;
    final first = _chapter.startOfBlock(block);
    final inBlock = _chapter.wordsInBlock(block);
    // Exact position in words, as a fraction of [dt] when it is not a whole
    // word: `(offset - first) / inBlock`, offset = w0 + (ms - t0) * dw / dt.
    final ms = positionMs < 0
        ? 0
        : positionMs > durationMs
        ? durationMs
        : positionMs;
    final s = _segmentOfMs(ms);
    final t0 = _anchorMs[s];
    final w0 = _anchorWords[s];
    final dt = _anchorMs[s + 1] - t0;
    final dw = _anchorWords[s + 1] - w0;
    final numerator = (w0 - first) * dt + (ms - t0) * dw;
    final fraction = numerator / (inBlock * dt);
    return PositionEstimate(
      word: word,
      block: block,
      blockFraction: fraction < 0
          ? 0
          : fraction > 1
          ? 1
          : fraction,
    );
  }

  /// The audio position (ms into the chapter) whose estimate is [block]: the
  /// inverse of [blockAt], for "Listen from about here". Returns -1 when
  /// there is no estimate or [block] is out of range.
  ///
  /// It is the earliest millisecond whose estimate lies in [block], so
  /// `blockAt(msOfBlock(b)) == b` for every block with counted words (when a
  /// chapter has more counted words than milliseconds a block can fall
  /// between two milliseconds; then the nearest millisecond is returned).
  /// A block with no counted words (an image, front or back matter) maps to
  /// where the next counted block starts; with none after it, to the end of
  /// the chapter. The first block maps to 0.
  int msOfBlock(int block) {
    if (block < 0 || block >= _chapter.blockCount) return -1;
    // A very short chapter has only its start.
    if (noEstimate == NoEstimateReason.veryShort) return 0;
    if (noEstimate != null) return -1;
    final first = _chapter.startOfBlock(block); // words before the block
    if (first <= 0) return 0;
    if (first >= _chapter.totalWords) return durationMs;
    final s = _segmentOfOffset(first);
    final t0 = _anchorMs[s];
    final w0 = _anchorWords[s];
    final dt = _anchorMs[s + 1] - t0;
    final dw = _anchorWords[s + 1] - w0;
    // The first ms whose word offset w0 + (ms - t0) * dw / dt exceeds [first]
    // (word `first` is the previous block's last): floor(...) + 1.
    final ms = t0 + ((first - w0) * dt) ~/ dw + 1;
    return ms > durationMs ? durationMs : ms;
  }
}
