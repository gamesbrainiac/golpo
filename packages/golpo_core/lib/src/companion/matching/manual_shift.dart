/// How the user's corrections move the chapters after them
/// (add-companion-texts task 3.28, owner decision of 2026-12-27).
///
/// An audiobook that only counts on ("Chapter 6" is really chapter 5.5 or an
/// interlude) puts every later match one off. When the user corrects one
/// chapter, the later ones move with it, up to the next chapter the user
/// corrected. [ManualShift] works that out from three inputs only: the two
/// title lists, the automatic alignment and the manual rows. The same inputs
/// always give the same rows, so an edit, a re-match and a restored backup
/// agree.
///
/// The rule, for the rows between a corrected row and the next one:
///
/// 1. **The correction agrees with the automatic match** (the same text
///    chapter, or it fills a hole between two automatic matches): the later
///    rows are the automatic ones. A hole is filled in order.
/// 2. **Otherwise the later rows are counted**: each takes the next text
///    chapter. A bare number that says something else is ignored; only a JUMP
///    in the audio's own numbers (an abridged recording: "Chapter 7" straight
///    after "Chapter 3") skips as many text chapters.
/// 3. **A row whose real name matches keeps its text chapter** and the count
///    goes on from there. A counted row before it that no longer fits is
///    left without a match.
/// 4. Front and back matter, credits and part headings ("Part Two") take no
///    part in the count: they keep their own match and use up no chapter.
/// 5. "No match" set by hand starts no count and uses up its place in one.
///
/// Rows before the first corrected one stay automatic. No automatic row
/// shares a text chapter with a manual row or sits after the text chapter of
/// a later manual row; such a row has no match.
library;

import 'align.dart';
import 'match_store.dart';
import 'score.dart';
import 'title_fold.dart';
import 'title_lexicon.dart';

/// Confidence of a row placed by counting on from a correction. Chosen: the
/// same trust as a match by order.
const double kCountedScore = kOrderOnlyScore;

/// Confidence of a counted row whose real name shares no word with the text
/// chapter's name; always "to check". Chosen.
const double kCountedNameDisagreesScore = 0.5;

/// Prepared titles and the automatic alignment of one book; [align] applies
/// any set of manual rows to them.
class ManualShift {
  /// Prepares the rule over [automatic], the alignment of the two lists
  /// without manual rows.
  ManualShift(List<String> audioTitles, List<String> textTitles, this.automatic)
    : _audio = scoredTitles(audioTitles),
      _text = scoredTitles(textTitles) {
    // Matching by order counts every body chapter, headings too; over the
    // limit no title is looked at.
    final matter = !automatic.overLimit;
    final headings = matter && !automatic.orderOnly;
    _audioAside = _asides(_audio, audioTitles, matter, headings);
    _textAside = _asides(_text, textTitles, matter, headings);
    for (final p in automatic.pairs) {
      _base[p.audio] = p;
    }
  }

  /// Aligns the lists and prepares the rule.
  factory ManualShift.of(
    List<String> audioTitles,
    List<String> textTitles, {
    bool singleFileWithoutChapters = false,
  }) => ManualShift(
    audioTitles,
    textTitles,
    alignChapters(
      audioTitles,
      textTitles,
      singleFileWithoutChapters: singleFileWithoutChapters,
    ),
  );

  /// The alignment without manual rows.
  final ChapterAlignment automatic;

  final List<ScoredTitle> _audio;
  final List<ScoredTitle> _text;
  late final List<bool> _audioAside;
  late final List<bool> _textAside;
  final Map<int, AlignedPair> _base = {};
  final Map<int, bool> _named = {};

  /// Whether a title of either list is a range ("Chapters 1-3").
  bool get hasRangeTitle => [
    _audio,
    _text,
  ].any((l) => l.any((t) => t.title.ordinals.any((o) => o.rangeEnd != null)));

  /// Whether text chapter [index] is no chapter of the story: front or back
  /// matter or a part heading.
  bool isTextAside(int index) => _textAside[index];

  /// The alignment with [fixed]: audio index to text index, or to null for
  /// "No match". Out-of-range entries are ignored.
  ChapterAlignment align(Map<int, int?> fixed) {
    final n = _audio.length;
    final m = _text.length;
    final manual = {
      for (final e in fixed.entries)
        if (e.key >= 0 &&
            e.key < n &&
            (e.value == null || (e.value! >= 0 && e.value! < m)))
          e.key: e.value,
    };
    if (manual.isEmpty || automatic.noChapters) return automatic;
    // Text chapters of the manual rows so far. A later one does not steer
    // the rows before it; those it collides with are dropped at the end.
    final taken = <int>{};

    int? slot(int from, {int skip = 0}) {
      var left = skip;
      for (var j = from; j < m; j++) {
        if (_textAside[j] || taken.contains(j)) continue;
        if (left-- == 0) return j;
      }
      return null;
    }

    final rows = List<AlignedPair?>.filled(n, null);
    var counting = false;
    var fillBelow = 0; // while > 0: fill a hole with chapters before this one
    var floor = -1; // automatic rows of this stretch sit after this chapter
    var start = 0; // first row of this stretch
    var next = 0; // the count: the next text chapter to try
    var previous = -1; // the counted row before, for a jump in the numbers
    for (var i = 0; i < n; i++) {
      final base = _base[i];
      final t = manual[i];
      if (t != null) {
        taken.add(t);
        if (counting && _audioAside[i] && _textAside[t]) {
          // Credits matched to a title page say nothing about the numbers.
          if (t >= next) next = t + 1;
          if (t > floor) floor = t;
          continue;
        }
        start = i + 1;
        floor = t;
        next = t + 1;
        previous = i;
        final hole = base == null ? _holeAround(i, t) : null;
        fillBelow = hole ?? 0;
        counting =
            base?.text != t &&
            hole == null &&
            !(_audioAside[i] && _textAside[t]);
        continue;
      }
      // A "No match" row uses up its place like any other but stays empty, so
      // setting it moves no other row.
      final open = !manual.containsKey(i);
      if (!counting) {
        if (base != null) {
          fillBelow = 0;
          if (open && base.text > floor && !taken.contains(base.text)) {
            rows[i] = base;
          }
        } else if (fillBelow > 0 && !_audioAside[i]) {
          final j = slot(next);
          if (j == null || j >= fillBelow) {
            fillBelow = 0;
          } else {
            if (open) rows[i] = _counted(i, j);
            next = j + 1;
          }
        }
        continue;
      }
      if (base != null &&
          base.text > floor &&
          !taken.contains(base.text) &&
          (_audioAside[i] || _textAside[base.text] || _isNamed(base))) {
        for (var k = i - 1; k >= start; k--) {
          final before = rows[k];
          if (before != null && before.text >= base.text) rows[k] = null;
        }
        if (open) rows[i] = base;
        next = base.text + 1;
        if (!_audioAside[i]) previous = i;
        continue;
      }
      if (_audioAside[i]) continue;
      // A jump that leads past the end is a slip in the title, not a jump.
      final j = slot(next, skip: _jump(previous, i)) ?? slot(next);
      previous = i;
      if (j == null) continue;
      if (open) rows[i] = base?.text == j ? base : _counted(i, j);
      next = j + 1;
    }

    // Nothing sits after the text chapter of a later manual row.
    var ceiling = m;
    final pairs = <AlignedPair>[];
    for (var i = n - 1; i >= 0; i--) {
      final row = rows[i];
      if (manual[i] case final t?) {
        pairs.add(
          AlignedPair(audio: i, text: t, confidence: 1, uncertain: false),
        );
        if (t < ceiling) ceiling = t;
      } else if (row != null && row.text < ceiling) {
        pairs.add(row);
      }
    }
    return ChapterAlignment(
      audioCount: n,
      textCount: m,
      pairs: pairs.reversed.toList(),
      orderOnly: automatic.orderOnly,
      overLimit: automatic.overLimit,
    );
  }

  /// When automatic matching left audio chapter [i] open and [t] lies
  /// between the automatic matches around it: the text chapter of the next
  /// one. Null when [t] does not fit there.
  int? _holeAround(int i, int t) {
    int? before;
    int? after;
    for (final p in automatic.pairs) {
      if (p.audio < i) before = p.text;
      if (p.audio > i) {
        after = p.text;
        break;
      }
    }
    if (after == null || t >= after) return null;
    return before == null || t > before ? after : null;
  }

  AlignedPair _counted(int i, int j) {
    if (automatic.overLimit) {
      return AlignedPair(
        audio: i,
        text: j,
        confidence: kOverLimitScore,
        uncertain: true,
      );
    }
    final a = _audio[i].names;
    final t = _text[j].names;
    final disagree =
        !automatic.orderOnly &&
        a.isNotEmpty &&
        t.isNotEmpty &&
        !a.any(t.contains);
    return AlignedPair(
      audio: i,
      text: j,
      confidence: disagree ? kCountedNameDisagreesScore : kCountedScore,
      uncertain: disagree,
    );
  }

  /// How many chapter numbers the audio itself leaves out between rows
  /// [before] and [i] (0 for the usual next number, a restart or titles
  /// without comparable numbers).
  int _jump(int before, int i) {
    if (before < 0) return 0;
    final a = _audio[before].ordinals;
    final b = _audio[i].ordinals;
    if (a.isEmpty || a.length != b.length) return 0;
    for (var k = 0; k < a.length; k++) {
      if (a[k].kind != b[k].kind) return 0;
      if (k + 1 < a.length && a[k].value != b[k].value) return 0;
    }
    // Bare numbers number the files, credits included.
    final steps = b.last.kind == OrdinalKind.bare ? i - before : 1;
    final gap = b.last.value - a.last.value - steps;
    return gap > 0 ? gap : 0;
  }

  /// Whether the two titles of [p] carry the same real name and it picks out
  /// this one chapter. A name many chapters share (the book's title in every
  /// file name) does not count; one that stands without any number ("Interlude"
  /// three times) does when both lists have it equally often.
  bool _isNamed(AlignedPair p) => _named[p.audio] ??= () {
    if (automatic.overLimit || automatic.orderOnly) return false;
    final a = _audio[p.audio];
    final t = _text[p.text];
    if (nameAgreement(a, t) < kUncertainBelow) return false;
    var inText = 0;
    for (final x in _text) {
      if (nameAgreement(a, x) >= kUncertainBelow) inText++;
    }
    var inAudio = 0;
    for (final x in _audio) {
      if (nameAgreement(x, t) >= kUncertainBelow) inAudio++;
    }
    if (inText == 1 && inAudio == 1) return true;
    return inText == inAudio && a.ordinals.isEmpty && t.ordinals.isEmpty;
  }();
}

const _headingKinds = {OrdinalKind.part, OrdinalKind.book, OrdinalKind.volume};

/// The chapters that are no chapters of the story: front and back matter
/// (with [matter]) and part, book and volume headings in a list that is mostly
/// numbered by chapter (with [headings]).
List<bool> _asides(
  List<ScoredTitle> list,
  List<String> titles,
  bool matter,
  bool headings,
) {
  final heading = [
    for (var i = 0; i < list.length; i++)
      headings && _looksLikeHeading(list[i], titles[i]),
  ];
  final chapters = list.where((t) {
    final f = t.finest;
    return f != null && !_headingKinds.contains(f.kind);
  }).length;
  final mostlyChapters = chapters > heading.where((h) => h).length;
  return [
    for (var i = 0; i < list.length; i++)
      (matter && list[i].matter.isMatter) || (mostlyChapters && heading[i]),
  ];
}

/// "PART TWO", "Book I: Boyhood"; not "The Storm, Part 2".
bool _looksLikeHeading(ScoredTitle t, String title) {
  final finest = t.finest;
  if (finest == null || !_headingKinds.contains(finest.kind)) return false;
  if (t.names.isEmpty) return true;
  final tokens = tokeniseTitle(title, TitleLexicon.english);
  return tokens.isNotEmpty &&
      _headingKinds.contains(TitleLexicon.english.kindWords[tokens.first.text]);
}

/// The stored rows of [alignment] with the manual rows [fixed]: one per
/// audio chapter.
List<MatchRow> matchRowsOf(ChapterAlignment alignment, Map<int, int?> fixed) {
  final pairs = {for (final p in alignment.pairs) p.audio: p};
  return [
    for (var i = 0; i < alignment.audioCount; i++)
      if (fixed.containsKey(i))
        MatchRow(
          audio: i,
          text: fixed[i],
          confidence: 1,
          uncertain: false,
          manual: true,
        )
      else if (pairs[i] case final p?)
        MatchRow(
          audio: i,
          text: p.text,
          confidence: p.confidence.clamp(0, 1).toDouble(),
          uncertain: p.uncertain,
          manual: false,
        )
      else
        unmatchedRow(i),
  ];
}

/// The automatic row of audio chapter [audio] without a text chapter.
MatchRow unmatchedRow(int audio) => MatchRow(
  audio: audio,
  text: null,
  confidence: 0,
  uncertain: false,
  manual: false,
);
