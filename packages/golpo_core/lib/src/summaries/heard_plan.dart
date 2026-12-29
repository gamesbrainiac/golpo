/// Which blocks of the companion text the listener has heard
/// (add-book-summaries design D5), without reading any text.
///
/// The heard stretches of audio go through the chapter matches and the
/// existing estimate ([ChapterEstimate]); there is no second position map.
/// Everything that is not certain falls on the side of too little text:
///
/// - The estimate is taken a margin earlier than the audio (see
///   [HeardMargins]), and the paragraph it falls into is left out. Where
///   listening began in the middle of a chapter the same holds the other way
///   round.
/// - A chapter heard to its end is taken whole, without an estimate.
/// - A chapter whose match is missing or doubtful gives no text and is listed
///   in [HeardPlan.leftOut]; so an interlude that no audio chapter is matched
///   to never appears.
/// - Blocks the word index does not count (images, licence texts, notes set
///   apart as back matter) are never part of the result: the reader of the
///   plan leaves them out. A front or back matter chapter that was played and
///   matched is there, with [HeardSection.matter] saying so.
library;

import 'dart:math' show max;

import '../companion/matching/audio_chapters.dart';
import '../companion/matching/length_shift.dart'
    show kShiftIntroSeconds, kShiftMinSpokenShare;
import '../companion/matching/match_store.dart' show MatchRow;
import '../companion/matching/matter.dart' show MatterPlacement;
import '../companion/matching/score.dart' show kUncertainBelow;
import '../companion/position/chapter_estimate.dart';
import '../companion/position/word_index.dart';
import 'played_audio.dart';

/// How far the text stays behind the audio, and when a chapter is over. The
/// values are chosen, not measured.
abstract final class HeardMargins {
  /// At least this much audio: a spoken introduction moves the whole
  /// estimate by about as much.
  static const leastMs = 30000;

  /// One part in this many of the audio since the last certain place (the
  /// chapter's start or a correction point): the pace is not even.
  static const driftShare = 10;

  /// A chapter heard to within this of its end is heard to the end.
  static const endMs = 5000;

  /// A chapter heard from within this of its start is heard from the start.
  static const startMs = 30000;
}

/// Limits on how fast a chapter can have been read. A text chapter with more
/// words than that holds more than the audio chapter reads (a whole book in
/// one text chapter, two audio chapters for one), and its end would be told
/// too early.
abstract final class HeardPace {
  /// No reader is this fast, in counted words per minute; it is high because
  /// every Chinese or Japanese character counts as one word.
  static const mostWordsPerMinute = 600;

  /// A chapter this much above the book's usual pace does not fit.
  static const mostAboveUsual = 1.6;

  /// Fewer chapters than this have no usual pace.
  static const leastChapters = 3;
}

/// Why a chapter that was played gives no text.
enum LeftOutReason {
  /// It has no text chapter, or one without words.
  noText,

  /// Its match is marked "to check".
  uncertainMatch,

  /// The chapter lengths say that the text is one chapter off from here on,
  /// and the listener has not answered that question yet.
  shiftSuspected,

  /// Several audio chapters are matched to its text chapter and not all of
  /// them were heard: which part belongs to which is not known.
  sharedText,

  /// The text chapter holds more than the audio chapter can have read.
  doesNotFit,

  /// Only part of it was heard and there is no estimate of the place: its
  /// length is not known, or it is one long file and the estimate over the
  /// whole book is off.
  noEstimate,
}

/// The heard part of one text chapter.
final class HeardSection {
  /// Creates a section.
  HeardSection({
    required this.audioChapter,
    required this.textChapter,
    required this.matter,
    required this.complete,
    required List<(int, int)> blocks,
  }) : blocks = List.unmodifiable(blocks);

  /// The player's index of the audio chapter; the last one when several read
  /// this text chapter.
  final int audioChapter;

  /// Index of the text chapter.
  final int textChapter;

  /// Whether the text chapter is front or back matter by its title.
  final MatterPlacement matter;

  /// Whether the whole chapter was heard.
  final bool complete;

  /// The heard blocks as (first, end) with the end left out; in order, apart
  /// and never empty.
  final List<(int, int)> blocks;

  @override
  bool operator ==(Object other) =>
      other is HeardSection &&
      other.audioChapter == audioChapter &&
      other.textChapter == textChapter &&
      other.matter == matter &&
      other.complete == complete &&
      other.blocks.length == blocks.length &&
      [for (var i = 0; i < blocks.length; i++) other.blocks[i] == blocks[i]]
          .every((same) => same);

  @override
  int get hashCode => Object.hash(
    audioChapter,
    textChapter,
    matter,
    complete,
    Object.hashAll(blocks),
  );

  @override
  String toString() =>
      'HeardSection(audio $audioChapter, text $textChapter, $blocks'
      '${complete ? ', complete' : ''})';
}

/// What was heard of a book.
final class HeardPlan {
  /// Creates a plan.
  HeardPlan({
    required List<HeardSection> sections,
    required Map<int, LeftOutReason> leftOut,
  }) : sections = List.unmodifiable(sections),
       leftOut = Map.unmodifiable(leftOut);

  /// The heard text, in the order of the audiobook. The last one holds the
  /// furthest place.
  final List<HeardSection> sections;

  /// Audio chapters that were played, at least in part, and give no text.
  final Map<int, LeftOutReason> leftOut;

  /// Nothing can be told yet.
  bool get isEmpty => sections.isEmpty;
}

/// The estimate of a matched audio chapter; asked only for chapters heard in
/// part.
typedef EstimateOfChapter = Future<ChapterEstimate> Function(
  int audioChapter,
  int durationMs,
  int? textChapter,
);

/// Works out the [HeardPlan].
///
/// [matches] are the stored rows of [audio]'s chapters, [shiftFrom] is the
/// audio chapter from which a correction is suggested
/// (`ChapterMatcher.shiftSuggestion`), or null.
Future<HeardPlan> planHeardText({
  required Iterable<PlayedSpan> played,
  required AudioChapterList audio,
  required List<MatchRow> matches,
  required WordIndex index,
  required EstimateOfChapter estimate,
  int? shiftFrom,
}) async {
  final runs = heardRuns(played);
  final sections = <HeardSection>[];
  final leftOut = <int, LeftOutReason>{};
  HeardPlan done() => HeardPlan(sections: sections, leftOut: leftOut);
  if (runs.isEmpty) return done();

  final chapters = [for (final c in audio.chapters) _Heard.of(c, runs)];
  if (audio.origin == AudioChapterOrigin.wholeBook) {
    final heard = chapters.firstOrNull;
    if (heard == null || !heard.any) return done();
    final blocks = await _wholeBook(heard, index, estimate);
    if (blocks is LeftOutReason) {
      leftOut[0] = blocks;
    } else {
      sections.addAll(blocks as List<HeardSection>);
    }
    return done();
  }

  final rows = {for (final r in matches) r.audio: r};
  final readers = <int, List<_Heard>>{};
  for (final c in chapters) {
    if (rows[c.audio]?.text case final t?) (readers[t] ??= []).add(c);
  }
  final fits = _PaceCheck(index, readers);

  for (final heard in chapters) {
    if (!heard.any) continue;
    final row = rows[heard.audio];
    final text = row?.text;
    void leave(LeftOutReason why) => leftOut[heard.audio] = why;
    if (row == null ||
        text == null ||
        text >= index.chapters.length ||
        index.chapters[text].totalWords == 0) {
      leave(LeftOutReason.noText);
      continue;
    }
    if (!row.manual && (row.uncertain || row.confidence < kUncertainBelow)) {
      leave(LeftOutReason.uncertainMatch);
      continue;
    }
    if (shiftFrom != null && heard.audio >= shiftFrom) {
      leave(LeftOutReason.shiftSuspected);
      continue;
    }
    if (heard.durationMs == null) {
      leave(LeftOutReason.noEstimate);
      continue;
    }
    if (!fits.fits(text)) {
      leave(LeftOutReason.doesNotFit);
      continue;
    }
    final chapter = index.chapters[text];
    final all = readers[text]!;
    final List<(int, int)>? blocks;
    if (all.length > 1) {
      if (!all.every((r) => r.whole)) {
        leave(LeftOutReason.sharedText);
        continue;
      }
      if (heard != all.last) continue;
      blocks = [(0, chapter.blockCount)];
    } else {
      blocks = await _blocksOf(
        heard,
        chapter.blockCount,
        () => estimate(heard.audio, heard.durationMs!, text),
        (e, block) => block,
      );
    }
    if (blocks == null) {
      leave(LeftOutReason.noEstimate);
    } else if (_section(heard.audio, text, chapter, blocks) case final s?) {
      sections.add(s);
    }
  }
  return done();
}

/// One audio chapter and the stretches of it that were heard, in ms after its
/// start.
final class _Heard {
  _Heard._(this.audio, this.durationMs, this.runs);

  factory _Heard.of(AudioChapter c, List<PlayedSpan> runs) {
    final start = c.start?.inMilliseconds;
    final end = c.end?.inMilliseconds;
    // Without lengths nothing says which chapter the played audio was in.
    if (start == null || end == null) return _Heard._(c.index, null, runs);
    return _Heard._(c.index, end - start, [
      for (final r in runs)
        if (r.startMs < end && r.endMs > start)
          PlayedSpan(
            max(0, r.startMs - start),
            r.endMs.clamp(start, end) - start,
          ),
    ]);
  }

  final int audio;
  final int? durationMs;
  final List<PlayedSpan> runs;

  bool get any => runs.isNotEmpty;

  bool fromStart(PlayedSpan r) => r.startMs <= HeardMargins.startMs;

  bool toEnd(PlayedSpan r) => r.endMs >= durationMs! - HeardMargins.endMs;

  bool get whole =>
      durationMs != null && runs.any((r) => fromStart(r) && toEnd(r));
}

/// The heard blocks among [blockCount], or null when there is no estimate.
/// [flat] numbers an estimated block in the space of [blockCount].
Future<List<(int, int)>?> _blocksOf(
  _Heard heard,
  int blockCount,
  Future<ChapterEstimate> Function() estimate,
  int Function(ChapterEstimate, int block) flat,
) async {
  if (heard.whole) return [(0, blockCount)];
  final e = await estimate();
  // Only its start is known: nothing until it is over.
  if (e.kind == EstimateKind.startOnly) return const [];
  if (!e.hasEstimate) return null;
  int margin(int ms) => max(
    HeardMargins.leastMs,
    (ms - e.map!.anchorBefore(ms)) ~/ HeardMargins.driftShare,
  );
  int blockAt(int ms) => flat(e, e.map!.blockAt(ms));
  final out = <(int, int)>[];
  for (final r in heard.runs) {
    var first = 0;
    if (!heard.fromStart(r)) {
      final from = r.startMs + margin(r.startMs);
      if (from >= heard.durationMs!) continue;
      first = blockAt(from) + 1;
    }
    var end = blockCount;
    if (!heard.toEnd(r)) {
      final to = r.endMs - margin(r.endMs);
      if (to <= 0) continue;
      end = blockAt(to);
    }
    if (first < end) out.add((first, end));
  }
  return out;
}

/// The section of [blocks], or null when no counted word is in them.
HeardSection? _section(
  int audio,
  int text,
  ChapterWordIndex chapter,
  List<(int, int)> blocks,
) {
  final merged = <(int, int)>[];
  for (final (first, end) in blocks) {
    if (merged.isNotEmpty && first <= merged.last.$2) {
      final last = merged.removeLast();
      merged.add((last.$1, max(last.$2, end)));
    } else {
      merged.add((first, end));
    }
  }
  int before(int block) => block < chapter.blockCount
      ? chapter.startOfBlock(block)
      : chapter.totalWords;
  merged.removeWhere((b) => before(b.$1) == before(b.$2));
  if (merged.isEmpty) return null;
  return HeardSection(
    audioChapter: audio,
    textChapter: text,
    matter: chapter.matter,
    complete: merged.first == (0, chapter.blockCount),
    blocks: merged,
  );
}

/// One long file without chapters: the text body, cut into its chapters. A
/// [LeftOutReason] or a list of sections.
Future<Object> _wholeBook(
  _Heard heard,
  WordIndex index,
  EstimateOfChapter estimate,
) async {
  final duration = heard.durationMs;
  if (duration == null || duration <= 0) return LeftOutReason.noEstimate;
  final body = index.bodySpace;
  if (body.totalWords == 0) return LeftOutReason.noText;
  if (body.totalWords > HeardPace.mostWordsPerMinute * duration / 60000) {
    return LeftOutReason.doesNotFit;
  }
  final flat = await _blocksOf(
    heard,
    body.blockCount,
    () => estimate(0, duration, null),
    (_, block) => block,
  );
  if (flat == null) return LeftOutReason.noEstimate;
  final sections = <HeardSection>[];
  var start = 0;
  for (var c = 0; c < index.chapters.length; c++) {
    final chapter = index.chapters[c];
    final end = start + chapter.blockCount;
    if (chapter.matter == MatterPlacement.body) {
      final section = _section(0, c, chapter, [
        for (final (a, b) in flat)
          if (a < end && b > start)
            (max(a, start) - start, (b < end ? b : end) - start),
      ]);
      if (section != null) sections.add(section);
    }
    start = end;
  }
  return sections;
}

/// See [HeardPace].
final class _PaceCheck {
  _PaceCheck(WordIndex index, Map<int, List<_Heard>> readers) {
    final usual = <double>[];
    readers.forEach((text, audio) {
      if (text >= index.chapters.length) return;
      var ms = 0;
      for (final a in audio) {
        ms += a.durationMs ?? 0;
      }
      final words = index.chapters[text].totalWords;
      if (ms <= 0) return;
      _raw[text] = words * 60000 / ms;
      // As the check of the chapter lengths does: the spoken introduction
      // makes short chapters look slow.
      final spoken = max(
        ms - kShiftIntroSeconds * 1000,
        ms * kShiftMinSpokenShare,
      );
      _spoken[text] = words * 60000 / spoken;
      if (words > 0) usual.add(_spoken[text]!);
    });
    usual.sort();
    _usual = usual.length < HeardPace.leastChapters
        ? null
        : usual[(usual.length - 1) ~/ 2];
  }

  final Map<int, double> _raw = {};
  final Map<int, double> _spoken = {};
  late final double? _usual;

  bool fits(int text) {
    final raw = _raw[text];
    if (raw == null || raw > HeardPace.mostWordsPerMinute) return false;
    final usual = _usual;
    return usual == null || _spoken[text]! <= usual * HeardPace.mostAboveUsual;
  }
}
