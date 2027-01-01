/// Makes the map of a book while its words are still arriving.
///
/// The pieces that were listened to are laid in the order of the book and
/// compared with the whole text, wherever files and chapters end. A new piece
/// is compared with the part of the text that is still free around it; what
/// was found well before the end of a part stays as it is. When every file
/// was listened to, everything is compared once more as a whole.
///
/// Synchronous, and up to seconds of work for a whole book: the app uses
/// `IsolateMapMaker`.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../listening/folded_words.dart';
import 'audio_text_map.dart';
import 'book_audio_map.dart';
import 'heard_piece.dart';
import 'map_result.dart';
import 'map_text.dart';
import 'map_zone_writer.dart';
import 'word_comparison.dart';

/// So many words at the end of a part may still be placed differently when
/// more arrive.
const int kUnsureWords = 200;

/// The share of the text's words that must be heard, or there is no map.
const double kLeastHeardShare = 0.6;

/// Found words from which on a part of a book can have a map.
const int _leastFound = 60;

/// Of the words heard in a part of a book so many must be from the text;
/// introductions and comments may be long.
const double _leastOfHeard = 0.2;

/// Words heard after which a book that does not fit is given up early.
const int _enoughToRefuse = 3000;

/// How far around the expected word a new part is looked for first, in words
/// of the text, and how much longer parts do without.
const int _hintWords = 10000;
const int _hintMostHeard = 2000;

/// One uninterrupted part of a file that was listened to.
final class _Part {
  _Part(this.file, this.from, this.to);

  final int file;
  int from;
  int to;

  /// Numbers of its tokens among all that were heard, in order.
  final List<int> tokens = [];
}

/// See the library comment.
final class MapMaker {
  /// A maker for audio files of [fileDurationsMs], in the order of the book,
  /// and [text].
  MapMaker({required this.text, required List<int> fileDurationsMs})
    : fileDurationsMs = List.unmodifiable(fileDurationsMs) {
    if (fileDurationsMs.any((d) => d < 0 || d > 0x7fffffff)) {
      throw ArgumentError.value(fileDurationsMs, 'fileDurationsMs');
    }
  }

  /// The text.
  final MapText text;

  /// Length of each audio file.
  final List<int> fileDurationsMs;

  final List<_Part> _parts = []; // in the order of the book
  final FoldedWords _heard = FoldedWords();

  // Per token heard: its number among equal words, its time, and the token of
  // the text it is, or -1.
  final List<int> _ids = [];
  final List<int> _startMs = [];
  final List<int> _endMs = [];
  final List<int> _partner = [];

  // Tokens heard when everything was last compared.
  var _comparedWhole = 0;

  /// Adds what was heard in [piece]. [nearWord], when known, is the word of
  /// the text expected at its start (from the chapter match or the estimate):
  /// a hint where to look first, never a limit.
  ///
  /// Throws an [ArgumentError] when the piece lies outside its file or
  /// overlaps one that was added before.
  void add(HeardPiece piece, {int? nearWord}) {
    final (part, first, count) = _insert(piece);
    if (_heard.words > kMaxMapWords || text.words > kMaxMapWords) return;
    if (count == 0) return;
    _compareNear(part, first, count, nearWord);
    // Much was heard and nothing of it fits where it should be: something
    // before it may be in the wrong place. The growing distance keeps the
    // work in proportion.
    final all = _heard.length;
    if (all < _comparedWhole * 5 ~/ 4 + 2 * kUnsureWords) return;
    final recent = part.tokens.skip(
      math.max(0, part.tokens.length - 2 * kUnsureWords),
    );
    final found = recent.where((t) => _partner[t] >= 0).length;
    if (found < 0.3 * recent.length) _compareAll();
  }

  (_Part, int, int) _insert(HeardPiece piece) {
    final HeardPiece(:file, :fromMs, :toMs) = piece;
    if (file < 0 ||
        file >= fileDurationsMs.length ||
        fromMs < 0 ||
        toMs <= fromMs ||
        toMs > fileDurationsMs[file]) {
      throw ArgumentError.value(piece, 'piece', 'outside the audio');
    }
    var at = 0;
    while (at < _parts.length &&
        (_parts[at].file < file ||
            _parts[at].file == file && _parts[at].from < fromMs)) {
      at++;
    }
    final before = at > 0 && _parts[at - 1].file == file
        ? _parts[at - 1]
        : null;
    final after = at < _parts.length && _parts[at].file == file
        ? _parts[at]
        : null;
    if ((before != null && before.to > fromMs) ||
        (after != null && after.from < toMs)) {
      throw ArgumentError.value(piece, 'piece', 'listened to twice');
    }
    final tokens = _take(piece);
    final _Part part;
    final int first;
    if (before != null && before.to == fromMs) {
      part = before..to = toMs;
      first = part.tokens.length;
      part.tokens.addAll(tokens);
      if (after != null && after.from == toMs) {
        part
          ..tokens.addAll(after.tokens)
          ..to = after.to;
        _parts.removeAt(at);
      }
    } else if (after != null && after.from == toMs) {
      part = after..from = fromMs;
      first = 0;
      part.tokens.insertAll(0, tokens);
    } else {
      part = _Part(file, fromMs, toMs)..tokens.addAll(tokens);
      first = 0;
      _parts.insert(at, part);
    }
    return (part, first, tokens.length);
  }

  /// Splits the words as the word index does and gives each its time.
  List<int> _take(HeardPiece piece) {
    final tokens = <int>[];
    var last = piece.fromMs;
    for (final word in piece.words) {
      final from = word.startMs.clamp(last, piece.toMs - 1);
      final to = word.endMs.clamp(from, piece.toMs);
      last = from;
      final first = _heard.length;
      _heard.add(word.text);
      var letters = 0;
      for (var t = first; t < _heard.length; t++) {
        letters += _heard.lettersOf(t) + 1;
      }
      var at = 0;
      for (var t = first; t < _heard.length; t++) {
        _ids.add(text.ids.idOf(_heard, t));
        _startMs.add(from + (to - from) * at ~/ letters);
        at += _heard.lettersOf(t) + 1;
        _endMs.add(from + (to - from) * at ~/ letters);
        _partner.add(-1);
        tokens.add(t);
      }
    }
    return tokens;
  }

  // ------------------------------------------------------------ comparing

  Int32List _inOrder() {
    final flat = Int32List(_heard.length);
    var at = 0;
    for (final part in _parts) {
      flat.setAll(at, part.tokens);
      at += part.tokens.length;
    }
    return flat;
  }

  WordComparison _comparison(Int32List flat) => WordComparison(
    text: text.tokens,
    textIds: text.idList,
    heard: _heard,
    heardTokens: flat,
    heardIds: Int32List.fromList([for (final t in flat) _ids[t]]),
  );

  void _compareAll() {
    _comparedWhole = _heard.length;
    final flat = _inOrder();
    _partner.fillRange(0, _partner.length, -1);
    _keep(
      flat,
      0,
      flat.length,
      _comparison(flat).compare(0, text.tokens.length, 0, flat.length),
    );
  }

  void _compareNear(_Part part, int first, int count, int? nearWord) {
    final flat = _inOrder();
    var offset = 0;
    for (final p in _parts) {
      if (identical(p, part)) break;
      offset += p.tokens.length;
    }
    final int lo = offset + math.max(0, first - kUnsureWords);
    final int hi =
        offset + math.min(part.tokens.length, first + count + kUnsureWords);
    for (var j = lo; j < hi; j++) {
      _partner[flat[j]] = -1;
    }
    var j0 = lo;
    while (j0 > 0 && _partner[flat[j0 - 1]] < 0) {
      j0--;
    }
    var j1 = hi;
    while (j1 < flat.length && _partner[flat[j1]] < 0) {
      j1++;
    }
    final i0 = j0 == 0 ? 0 : _partner[flat[j0 - 1]] + 1;
    final i1 = j1 == flat.length ? text.tokens.length : _partner[flat[j1]];
    final comparison = _comparison(flat);
    WordPairs? pairs;
    if (nearWord != null && count == part.tokens.length) {
      if (count <= _hintMostHeard && i1 - i0 > 2 * _hintWords) {
        final near = _tokenOf(nearWord);
        final pairsNear = comparison.compare(
          math.max(i0, near - _hintWords),
          math.min(i1, near + _hintWords),
          j0,
          j1,
        );
        if (pairsNear.length >= kLeastHeardShare * count) pairs = pairsNear;
      }
    }
    pairs ??= comparison.compare(
      i0,
      i1,
      j0,
      j1,
      fixedStart: j0 > 0,
      fixedEnd: j1 < flat.length,
    );
    _keep(flat, j0, j1, pairs);
  }

  /// The first token of [word], or the nearest there is.
  int _tokenOf(int word) {
    var lo = 0;
    var hi = text.tokens.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (text.tokens.wordOf(mid) >= word) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo;
  }

  /// Keeps the [pairs] among heard tokens [j0] to [j1] that have company: of
  /// the places around one, three more must be as far apart on both sides.
  void _keep(Int32List flat, int j0, int j1, WordPairs pairs) {
    for (var p = 0; p < pairs.length; p++) {
      _partner[flat[pairs.heard[p]]] = pairs.text[p];
    }
    // Five places from outside on either side count as company.
    final at = <int>[];
    var start = j0;
    for (var found = 0; start > 0 && found < 5 && j0 - start < 50; start--) {
      if (_partner[flat[start - 1]] >= 0) found++;
    }
    final end = math.min(flat.length, j1 + 50);
    for (var j = start; j < end; j++) {
      if (_partner[flat[j]] >= 0) at.add(j);
    }
    final alone = <int>[];
    for (var p = 0; p < at.length; p++) {
      if (at[p] < j0 || at[p] >= j1) continue;
      var near = 0;
      final last = math.min(at.length - 1, p + 5);
      for (var q = math.max(0, p - 5); q <= last; q++) {
        final dj = at[q] - at[p];
        final di = _partner[flat[at[q]]] - _partner[flat[at[p]]];
        if (di.abs() <= 5 && dj.abs() <= 5 && (di - dj).abs() <= 2) near++;
      }
      if (near < 4) alone.add(flat[at[p]]);
    }
    for (final t in alone) {
      _partner[t] = -1;
    }
  }

  // --------------------------------------------------------------- result

  /// Whether every file was listened to from start to end.
  bool get isComplete {
    var done = 0;
    for (final part in _parts) {
      if (part.from == 0 && part.to == fileDurationsMs[part.file]) done++;
    }
    return done == fileDurationsMs.where((d) => d > 0).length;
  }

  /// What the words added so far give.
  MapResult result() {
    final heard = _heard.words;
    final complete = isComplete;
    MapRefused refused(MapRefusal why, [int found = 0]) =>
        MapRefused(why, heardWords: heard, foundWords: found);

    if (text.words == 0) return refused(MapRefusal.emptyText);
    if (text.words > kMaxMapWords || heard > kMaxMapWords) {
      return refused(MapRefusal.tooLong);
    }
    if (heard == 0) {
      return complete
          ? refused(MapRefusal.nothingHeard)
          : const MapUndecided(heardWords: 0, foundWords: 0);
    }
    if (complete && _comparedWhole != _heard.length) _compareAll();

    final found = _foundWords();
    final n = found.words.length;
    final why = n >= kLeastHeardShare * heard
        ? MapRefusal.textMuchLonger
        : MapRefusal.otherText;
    if (complete) {
      // A text of nothing but front matter is judged as a whole.
      final body = text.bodyWords;
      final share = body == 0
          ? n / text.words
          : text.bodyWordsAmong(found.words) / body;
      if (share < kLeastHeardShare) return refused(why, n);
    } else if (n < _leastFound ||
        n < kLeastHeardShare * found.passed ||
        n < _leastOfHeard * heard) {
      return heard < _enoughToRefuse
          ? MapUndecided(heardWords: heard, foundWords: n)
          : refused(why, n);
    }
    return MapFits(_map(), heardWords: heard, foundWords: n);
  }

  /// The words of the text that were heard, rising, and how many words the
  /// text has from the first to the last of each part without a break.
  ({List<int> words, int passed}) _foundWords() {
    final words = <int>[];
    var passed = 0;
    _Part? before;
    for (final part in _parts) {
      var joined = before != null && _meet(before, part);
      for (final t in part.tokens) {
        if (_partner[t] < 0) continue;
        final word = text.tokens.wordOf(_partner[t]);
        if (words.isNotEmpty && word <= words.last) continue;
        passed += joined && words.isNotEmpty ? word - words.last : 1;
        words.add(word);
        joined = true;
      }
      before = part;
    }
    return (words: words, passed: passed);
  }

  /// Whether nothing between [a] and [b] was left out.
  bool _meet(_Part a, _Part b) {
    if (b.from != 0 || a.to != fileDurationsMs[a.file]) return false;
    for (var f = a.file + 1; f < b.file; f++) {
      if (fileDurationsMs[f] > 0) return false;
    }
    return a.file != b.file;
  }

  BookAudioMap _map() {
    final pace = _lettersPerMs();
    final writers = <int, MapZoneWriter>{};
    var word = 0;
    for (final part in _parts) {
      final writer = writers[part.file] ??= MapZoneWriter(
        durationMs: fileDurationsMs[part.file],
        textWords: text.words,
        lastWord: word,
      );
      writer.skipTo(part.from);
      _write(part, writer, pace);
      word = writer.lastWord;
    }
    return BookAudioMap([
      for (var f = 0; f < fileDurationsMs.length; f++) writers[f]?.finish(),
    ]);
  }

  void _write(_Part part, MapZoneWriter writer, double pace) {
    final tokens = part.tokens;
    final first = tokens.indexWhere((t) => _partner[t] >= 0);
    if (first < 0) {
      writer.gapTo(part.to);
      return;
    }
    if (_spoken(_heard, tokens, 0, first) >= mapGapWords) {
      writer.gapTo(
        math.min(_endMs[tokens[first - 1]], _startMs[tokens[first]]),
      );
    }
    var last = -1;
    for (var k = first; k < tokens.length; k++) {
      final t = tokens[k];
      if (_partner[t] < 0) continue;
      if (last >= 0) _hole(tokens, last, k, writer, pace);
      writer.word(text.tokens.wordOf(_partner[t]), _startMs[t]);
      last = k;
    }
    if (_spoken(_heard, tokens, last + 1, tokens.length) >= mapGapWords) {
      writer
        ..endRun(_endMs[tokens[last]])
        ..gapTo(part.to);
    } else {
      writer.endRun(part.to);
    }
  }

  /// What lies between the found tokens at [k1] and [k2] of a part.
  void _hole(
    List<int> tokens,
    int k1,
    int k2,
    MapZoneWriter writer,
    double pace,
  ) {
    final i1 = _partner[tokens[k1]] + 1;
    final i2 = _partner[tokens[k2]];
    if (i2 == i1 && k2 == k1 + 1) return;
    final from = _endMs[tokens[k1]];
    final to = math.max(from, _startMs[tokens[k2]]);
    final inText = _spoken(text.tokens, null, i1, i2);
    final inSound = _spoken(_heard, tokens, k1 + 1, k2);
    if (inSound - inText >= mapGapWords) {
      writer
        ..endRun(from)
        ..gapTo(to);
      return;
    }
    var letters = 0;
    for (var i = i1; i < i2; i++) {
      letters += _lettersOf(text.tokens, i);
    }
    // Where the sound has the time for the words, they were read and only not
    // understood (dialect, names).
    if (inText - inSound >= mapGapWords && (to - from) * pace < .6 * letters) {
      writer.endRun(to);
      return;
    }
    var at = 0;
    for (var i = i1; i < i2; i++) {
      writer.word(
        text.tokens.wordOf(i),
        from + (to - from) * at ~/ math.max(1, letters),
      );
      at += _lettersOf(text.tokens, i);
    }
  }

  /// How many words [from] to [to] of [words] are when spoken, where [list]
  /// names the tokens (all of them in order when null).
  static int _spoken(FoldedWords words, List<int>? list, int from, int to) {
    var n = 0;
    var last = -1;
    for (var k = from; k < to; k++) {
      final t = list == null ? k : list[k];
      // About one word for a digit: "1893", "eighteen hundred ninety-three".
      if (words.isNumber(t)) {
        n += math.max(1, words.lettersOf(t));
      } else if (words.wordOf(t) != last) {
        n++;
      }
      last = words.wordOf(t);
    }
    return n;
  }

  static int _lettersOf(FoldedWords words, int t) =>
      words.isNumber(t) ? 5 * words.lettersOf(t) : words.lettersOf(t);

  /// How fast the narrator reads, pauses included.
  double _lettersPerMs() {
    var letters = 0;
    var ms = 0;
    for (final part in _parts) {
      for (var k = 1; k < part.tokens.length; k++) {
        final a = part.tokens[k - 1];
        final b = part.tokens[k];
        if (_partner[a] < 0 || _partner[b] != _partner[a] + 1) continue;
        letters += _lettersOf(text.tokens, _partner[a]);
        ms += _startMs[b] - _startMs[a];
      }
    }
    return ms == 0 ? 0.014 : letters / ms;
  }
}
