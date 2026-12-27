/// The search by listening: where in the companion text are the words the
/// device's speech recognition just heard?
///
/// Nearest first: around the estimate, the matched chapter, its neighbours,
/// the whole book; the farther away, the more evidence is asked for. A
/// wrong place is worse than none, so repeated passages and weak matches end
/// as [ListeningUnsure].
///
/// Pure Dart and light: chapters are read one at a time and only when the
/// nearer search failed, nothing of a chapter is kept after it was searched
/// but a few numbers, nothing is written, and there is no global state, so the
/// search can run in an isolate.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import '../matching/matter.dart' show MatterPlacement;
import '../model/text_model.dart';
import '../position/chapter_estimate.dart';
import '../position/word_index.dart';
import 'folded_words.dart';
import 'heard_window.dart';
import 'listening_result.dart';
import 'place_finder.dart';

/// Reads text chapter [chapter] (an index in `WordIndex.chapters`); null when
/// it cannot be read. In the app: `TextCacheStore.readChapter`, with null for
/// anything but a ready chapter.
typedef ListeningChapterReader = FutureOr<TextChapter?> Function(int chapter);

/// The least a place must show to be believed, per [ListeningZone].
typedef _Demand = ({double bits, double agreement, int words});

const Map<ListeningZone, _Demand> _demands = {
  ListeningZone.nearEstimate: (bits: 48, agreement: 0.55, words: 7),
  ListeningZone.matchedChapter: (bits: 56, agreement: 0.6, words: 8),
  ListeningZone.neighbourChapter: (bits: 62, agreement: 0.6, words: 8),
  ListeningZone.wholeBook: (bits: 70, agreement: 0.65, words: 9),
};

/// Another place this close behind the best one (in bits, and as a share of
/// the best) could be the right one.
const double _leadBits = 12;
const double _leadShare = 0.15;

/// A place that accounts for less than half of the window is a chapter title, a
/// quotation or a refrain inside other words, or the story beginning after a
/// spoken announcement. Only a long piece that agrees well is believed then.
const double _fullCoverage = 0.5;
const _Demand _pieceDemand = (bits: 80, agreement: 0.75, words: 10);

/// A believable place where fewer words agree than this may be a passage that
/// is told again with changes nearby (fairy tales do that): the next chapters
/// are read too before it is accepted.
const double _clearAgreement = 0.8;

/// Fewer heard words, or fewer different ones, are never searched for.
const int _minWords = 8;
const int _minDifferentWords = 6;

/// Only the last so many heard tokens are used (a window is 10 to 15 seconds,
/// 25 to 50 words; more only costs time).
const int _maxTokens = 240;

/// Below this, a place is no more than words that happen to meet.
const double _resemblanceBits = 30;

/// How far the estimate may be off and still count as "near", at least, and as
/// a share of the space it runs over.
const int _minNearWords = 200;
const double _nearShare = 0.05;

/// The estimate vouches for a place (and less evidence will do) only within
/// this many words: 5 % of a whole book are thousands of words, enough for a
/// chance resemblance.
const int _maxVouchedWords = 600;

/// Finds [heard] in the text [index] was built from.
///
/// [estimate] is the current estimate of the audio chapter; without one (or
/// with one that covers nothing) the whole book is searched. [readChapter]
/// is called for one chapter at a time. [isCancelled] is asked before every
/// chapter, after giving the event loop a turn.
///
/// Never throws for anything in the texts or the words; an exception of
/// [readChapter] passes through.
Future<ListeningResult> findByListening({
  required HeardWindow heard,
  required WordIndex index,
  required ListeningChapterReader readChapter,
  ChapterEstimate? estimate,
  bool Function()? isCancelled,
}) => _Search(heard, index, readChapter, estimate, isCancelled).run();

final class _Search {
  _Search(
    this.window,
    this.index,
    this.readChapter,
    this.estimate,
    this.isCancelled,
  );

  final HeardWindow window;
  final WordIndex index;
  final ListeningChapterReader readChapter;
  final ChapterEstimate? estimate;
  final bool Function()? isCancelled;

  late final HeardProfile profile;

  // For each heard token: its word, and how much of that word is over when the
  // token is.
  final List<({int word, double share})> _source = [];

  // Counted words before each chapter, all chapters.
  late final Int64List _before;

  // Where the estimate is on that line, and how far off it may be.
  int? _expected;
  int _near = 0;

  // The chapter to begin with, and whether the audio chapter is matched to it.
  int? _home;
  bool _matched = false;

  final List<Place> _places = [];

  // The chapters of the round just read, when there is another round: an
  // unclear hit in them waits for it.
  List<int> _compareFurther = const [];

  Future<ListeningResult> run() async {
    _prepareHeard();
    if (profile.length < _minWords || profile.different < _minDifferentWords) {
      return const ListeningUnsure(ListeningUnsureReason.tooFewWords);
    }
    _prepareEstimate();

    final count = index.chapters.length;
    final home = _home;
    final rounds = home == null
        ? [
            [for (var c = 0; c < count; c++) c],
          ]
        : [
            [home],
            [if (home > 0) home - 1, if (home + 1 < count) home + 1],
            [
              for (var d = 2; d < count; d++) ...[
                if (home - d >= 0) home - d,
                if (home + d < count) home + d,
              ],
            ],
          ];
    var first = true;
    for (final (r, round) in rounds.indexed) {
      for (final chapter in round) {
        if (index.chapters[chapter].totalWords == 0) continue;
        // Microtasks alone would never let a cancel message in.
        if (!first) await Future<void>(() {});
        first = false;
        if (isCancelled?.call() ?? false) {
          return const ListeningNothing(ListeningNothingReason.cancelled);
        }
        final content = await readChapter(chapter);
        final words = content == null ? null : _fold(content, chapter);
        if (words == null) {
          return const ListeningNothing(ListeningNothingReason.textUnreadable);
        }
        profile.count(words);
        _places.addAll(findPlaces(profile, words, chapter));
      }
      _compareFurther = r + 1 < rounds.length ? round : const [];
      final decided = _decide();
      if (decided != null) return decided;
    }
    return _giveUp();
  }

  void _prepareHeard() {
    final all = FoldedWords();
    final sources = <({int word, double share})>[];
    for (var w = 0; w < window.words.length; w++) {
      final from = all.length;
      all.add(window.words[w].text);
      final n = all.length - from;
      for (var k = 1; k <= n; k++) {
        sources.add((word: w, share: k / n));
      }
    }
    var tokens = all;
    var skip = 0;
    if (all.length > _maxTokens) {
      final firstWord = sources[all.length - _maxTokens].word;
      tokens = FoldedWords();
      for (var w = firstWord; w < window.words.length; w++) {
        tokens.add(window.words[w].text);
      }
      skip = all.length - tokens.length;
    }
    _source.addAll(sources.skip(skip));
    final doubt = Float64List(tokens.length);
    for (var i = 0; i < doubt.length; i++) {
      final c = window.words[_source[i].word].confidence;
      doubt[i] = c == null || !(c > 0 && c <= 1) ? 1 : 0.5 + c / 2;
    }
    profile = HeardProfile(tokens, doubt);
  }

  void _prepareEstimate() {
    final chapters = index.chapters;
    _before = Int64List(chapters.length + 1);
    for (var c = 0; c < chapters.length; c++) {
      _before[c + 1] = _before[c] + chapters[c].totalWords;
    }
    final estimate = this.estimate;
    if (estimate == null) return;
    final matched = estimate.matchedChapter;
    if (matched != null && matched >= 0 && matched < chapters.length) {
      _home = matched;
      _matched = true;
    }
    final at = estimate.at(window.endMs);
    if (at == null || at.chapter >= chapters.length) return;
    _home = at.chapter;
    final body = estimate.body;
    final local = body == null
        ? at.word
        : at.word - body.startOfBlock(body.flatBlock(at.chapter, 0));
    _expected = _before[at.chapter] + local;
    _near = math.max(
      _minNearWords,
      (estimate.space!.totalWords * _nearShare).ceil(),
    );
  }

  /// The counted words of [content], or null when they are not the ones the
  /// index was built from.
  FoldedWords? _fold(TextChapter content, int chapter) {
    final space = index.chapters[chapter];
    if (content.blocks.length != space.blockCount) return null;
    final words = FoldedWords();
    for (var b = 0; b < space.blockCount; b++) {
      // Front and back matter and pictures are not counted.
      if (space.wordsInBlock(b) == 0) continue;
      words.add(content.blocks[b].plainText);
      if (words.words != space.startOfBlock(b) + space.wordsInBlock(b)) {
        return null;
      }
    }
    return words;
  }

  int _distance(Place p) => (_before[p.chapter] + p.word - _expected!).abs();

  ListeningZone _zoneOf(Place p) {
    if (_expected != null &&
        _distance(p) <= math.min(_near, _maxVouchedWords)) {
      return ListeningZone.nearEstimate;
    }
    final home = _home;
    if (home == null) return ListeningZone.wholeBook;
    if (p.chapter == home) {
      return _matched
          ? ListeningZone.matchedChapter
          : ListeningZone.neighbourChapter;
    }
    return (p.chapter - home).abs() == 1
        ? ListeningZone.neighbourChapter
        : ListeningZone.wholeBook;
  }

  bool _believable(Place p, double bits) {
    bool meets(_Demand demand) =>
        bits >= demand.bits &&
        p.agreement >= demand.agreement &&
        p.agreeing >= demand.words;
    return meets(_demands[_zoneOf(p)]!) &&
        (p.coverage >= _fullCoverage || meets(_pieceDemand));
  }

  bool _unclear(Place p) =>
      p.agreement < _clearAgreement && _compareFurther.contains(p.chapter);

  /// The answer the places so far allow, or null to look farther.
  ListeningResult? _decide() {
    if (_places.isEmpty) return null;
    final ranked = [for (final p in _places) (place: p, bits: p.bits(profile))]
      ..sort((a, b) => b.bits.compareTo(a.bits));
    final best = ranked.first;
    final lead = math.max(_leadBits, best.bits * _leadShare);
    final close = [
      for (final r in ranked)
        if (r.bits > best.bits - lead) r,
    ];
    if (close.length == 1) {
      if (!_believable(best.place, best.bits)) return null;
      if (_unclear(best.place)) return null;
      final next = ranked.length > 1 ? ranked[1].bits : 0.0;
      return _found(best.place, best.bits, best.bits - next);
    }
    if (!close.any((r) => _believable(r.place, r.bits))) return null;
    // Several places: only the estimate can decide, and only when one is
    // where it points and every other is clearly not.
    if (_expected != null) {
      close.sort((a, b) => _distance(a.place).compareTo(_distance(b.place)));
      final nearest = close.first;
      final d = _distance(nearest.place);
      if (d <= _near &&
          _believable(nearest.place, nearest.bits) &&
          close
              .skip(1)
              .every((r) => _distance(r.place) >= math.max(2 * _near, 3 * d))) {
        return _found(nearest.place, nearest.bits, _leadBits);
      }
    }
    return ListeningUnsure(
      ListeningUnsureReason.severalPlaces,
      agreeing: best.place.agreeing,
    );
  }

  ListeningResult _giveUp() {
    var most = 0.0;
    for (var i = 0; i < profile.length; i++) {
      most += profile.bitsOf(i);
    }
    if (most < _demands[ListeningZone.nearEstimate]!.bits) {
      return const ListeningUnsure(ListeningUnsureReason.tooFewWords);
    }
    var best = 0.0;
    var agreeing = 0;
    for (final p in _places) {
      final bits = p.bits(profile);
      if (bits > best) (best, agreeing) = (bits, p.agreeing);
    }
    return best >= _resemblanceBits
        ? ListeningUnsure(
            ListeningUnsureReason.tooLittleAgreement,
            agreeing: agreeing,
          )
        : const ListeningNothing(ListeningNothingReason.notInText);
  }

  ListeningFound _found(Place p, double bits, double lead) {
    final zone = _zoneOf(p);
    final chapter = index.chapters[p.chapter];
    final block = chapter.blockOfWord(p.word)!;
    final surplus = math.min(bits - _demands[zone]!.bits + 12, lead);
    return ListeningFound(
      chapter: p.chapter,
      block: block,
      wordOffset: p.word,
      bodyWordOffset: chapter.matter == MatterPlacement.body
          ? index.bodySpace.startOfBlock(
                  index.bodySpace.flatBlock(p.chapter, 0),
                ) +
                p.word
          : null,
      audioMs: _timeOf(p.lastHeard),
      confidence: (p.agreement * (1 - math.exp(-surplus / 12))).clamp(0.0, 1.0),
      zone: zone,
      outsideMatchedChapter:
          estimate?.body == null && !(_matched && p.chapter == _home),
    );
  }

  /// When heard token [token] ended: from its word's own times, else in
  /// proportion between the nearest known times around it.
  int _timeOf(int token) {
    final length = math.max(0, window.endMs - window.startMs);
    int? known(int? ms) => ms == null || ms < 0 || ms > length ? null : ms;
    final (:word, :share) = _source[token];
    final own = window.words[word];
    final start = known(own.startMs);
    final end = known(own.endMs);
    if (start != null && end != null && end >= start) {
      return window.startMs + start + ((end - start) * share).round();
    }
    // Words over at the known moment before, and at the one after.
    var fromWords = 0.0;
    var fromMs = 0;
    var toWords = window.words.length.toDouble();
    var toMs = length;
    if (start != null) {
      fromWords = word.toDouble();
      fromMs = start;
    } else {
      for (var w = word - 1; w >= 0; w--) {
        final ms = known(window.words[w].endMs);
        final begin = known(window.words[w].startMs);
        if (ms == null && begin == null) continue;
        fromWords = ms != null ? w + 1.0 : w.toDouble();
        fromMs = ms ?? begin!;
        break;
      }
    }
    if (end != null && end >= fromMs) {
      toWords = word + 1.0;
      toMs = end;
    } else {
      for (var w = word + 1; w < window.words.length; w++) {
        final ms = known(window.words[w].startMs);
        final over = known(window.words[w].endMs);
        if (ms == null && over == null) continue;
        toWords = ms != null ? w.toDouble() : w + 1.0;
        toMs = ms ?? over!;
        break;
      }
    }
    if (toMs < fromMs) toMs = fromMs;
    final part = (word + share - fromWords) / (toWords - fromWords);
    return window.startMs +
        fromMs +
        ((toMs - fromMs) * part.clamp(0.0, 1.0)).round();
  }
}
