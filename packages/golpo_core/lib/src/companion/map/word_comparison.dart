/// Which heard word is which word of the text.
///
/// Runs of a few words that stand exactly once on each side come first, in the
/// longest row that rises on both; between them the same with shorter runs,
/// and what is left is compared exactly. So a book of 200,000 words needs no
/// table of its square.
///
/// Work and memory are bounded whatever the words are: the searches for runs
/// are linear, one exact comparison has at most [_maxCells] cells and all of
/// one [WordComparison.compare] together at most [_maxAllCells]. What would
/// need more stays without a partner.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../listening/folded_words.dart';

/// Pairs of token numbers (text, heard), rising on both sides.
final class WordPairs {
  /// Tokens of the text.
  final List<int> text = [];

  /// Tokens heard, as positions in the compared list.
  final List<int> heard = [];

  /// Number of pairs.
  int get length => text.length;

  /// Adds a pair.
  void add(int t, int h) {
    text.add(t);
    heard.add(h);
  }
}

/// Words of the longest run looked for first.
const int _longestRun = 4;

/// Up to this size a rectangle is compared exactly at once.
const int _smallCells = 40000;

/// 32 MB, and together about four seconds on a computer.
const int _maxCells = 32000000;
const int _maxAllCells = 200000000;

// Costs of the exact comparison. Opening a gap is dear and going on with it is
// cheap, so that what is missing stays in one piece and does not catch single
// words here and there.
const int _open = 20;
const int _goOn = 1;
const int _same = 20;
const int _similar = 8;
const int _number = -2;
const int _different = -12;
const int _never = -0x3fffffff;

/// Compares a text with the words heard.
final class WordComparison {
  /// [textIds] and [heardIds] number equal words alike; `textIds[i]` is token
  /// `i` of [text], `heardIds[j]` is token `heardTokens[j]` of [heard].
  WordComparison({
    required this.text,
    required this.textIds,
    required this.heard,
    required this.heardTokens,
    required this.heardIds,
  });

  /// The words of the text.
  final FoldedWords text;

  /// See the constructor.
  final Int32List textIds;

  /// The words heard.
  final FoldedWords heard;

  /// See the constructor.
  final Int32List heardTokens;

  /// See the constructor.
  final Int32List heardIds;

  late WordPairs _out;
  int _cellsLeft = 0;
  Uint8List _back = Uint8List(0);

  /// The pairs among text tokens [i0] to [i1] and heard tokens [j0] to [j1]
  /// (ends not included). [fixedStart] and [fixedEnd] say whether the words
  /// just outside belong together; an end that is not fixed is open: there
  /// both sides may have any amount of other words.
  WordPairs compare(
    int i0,
    int i1,
    int j0,
    int j1, {
    bool fixedStart = false,
    bool fixedEnd = false,
  }) {
    _out = WordPairs();
    _cellsLeft = _maxAllCells;
    _between(i0, i1, j0, j1, _longestRun, !fixedStart, !fixedEnd);
    return _out;
  }

  void _between(
    int i0,
    int i1,
    int j0,
    int j1,
    int run,
    bool openStart,
    bool openEnd, {
    bool repeated = false,
  }) {
    if (run < _longestRun && openStart != openEnd) {
      // Only one end is known and no longer run was found: what belongs
      // together is near that end.
      final mostText = 2 * (j1 - j0) + 200;
      final mostHeard = 2 * (i1 - i0) + 200;
      if (openStart) {
        i0 = math.max(i0, i1 - mostText);
        j0 = math.max(j0, j1 - mostHeard);
      } else {
        i1 = math.min(i1, i0 + mostText);
        j1 = math.min(j1, j0 + mostHeard);
      }
    }
    if (i1 <= i0 || j1 <= j0) return;
    final cells = (i1 - i0) * (j1 - j0);
    if (cells <= _smallCells) {
      return _exactly(i0, i1, j0, j1, openStart, openEnd);
    }
    if (run < 2) {
      if (cells <= _maxCells && cells <= _cellsLeft) {
        _exactly(i0, i1, j0, j1, openStart, openEnd);
      } else if (!repeated) {
        // No run stands once, as when a whole file is there twice: the first
        // of several is taken.
        _between(
          i0,
          i1,
          j0,
          j1,
          _longestRun,
          openStart,
          openEnd,
          repeated: true,
        );
      }
      return;
    }
    final anchors = _anchors(i0, i1, j0, j1, run, repeated);
    var i = i0;
    var j = j0;
    var open = openStart;
    for (var a = 0; a < anchors.length; a++) {
      final ai = anchors.text[a];
      final aj = anchors.heard[a];
      _between(i, ai, j, aj, run - 1, open, false, repeated: repeated);
      _out.add(ai, aj);
      i = ai + 1;
      j = aj + 1;
      open = false;
    }
    _between(i, i1, j, j1, run - 1, open, openEnd, repeated: repeated);
  }

  // ---------------------------------------------------------- runs of words

  /// The starts of runs of [run] words that stand once on each side (or, with
  /// [repeated], the first of each), in the longest row that rises on both.
  WordPairs _anchors(int i0, int i1, int j0, int j1, int run, bool repeated) {
    final none = WordPairs();
    final textRuns = i1 - i0 - run + 1;
    final heardRuns = j1 - j0 - run + 1;
    if (textRuns <= 0 || heardRuns <= 0) return none;
    // The table holds the shorter side, the longer one is only walked.
    final textInTable = textRuns < heardRuns;
    final a = textInTable ? textIds : heardIds;
    final b = textInTable ? heardIds : textIds;
    final a0 = textInTable ? i0 : j0;
    final b0 = textInTable ? j0 : i0;
    final aRuns = math.min(textRuns, heardRuns);
    final bRuns = math.max(textRuns, heardRuns);
    var size = 16;
    while (size < aRuns * 2) {
      size *= 2;
    }
    final slots = Int32List(size); // 1 + number of the run in a
    final seenA = Uint8List(aRuns); // at its first run: 1 once, 2 more often
    final seenB = Uint8List(aRuns);
    final atB = Int32List(aRuns);

    int slotOf(Int32List ids, int at) {
      var h = 0;
      for (var q = 0; q < run; q++) {
        h = ((h ^ ids[at + q]) * 0x01000193) & 0xffffffff;
        h ^= h >> 15;
      }
      var slot = h & (size - 1);
      while (slots[slot] != 0) {
        final other = a0 + slots[slot] - 1;
        var q = 0;
        while (q < run && a[other + q] == ids[at + q]) {
          q++;
        }
        if (q == run) break;
        slot = (slot + 1) & (size - 1);
      }
      return slot;
    }

    for (var r = 0; r < aRuns; r++) {
      final slot = slotOf(a, a0 + r);
      if (slots[slot] == 0) {
        slots[slot] = r + 1;
        seenA[r] = 1;
      } else {
        seenA[slots[slot] - 1] = 2;
      }
    }
    for (var r = 0; r < bRuns; r++) {
      final found = slots[slotOf(b, b0 + r)];
      if (found == 0) continue;
      if (seenB[found - 1] == 0) {
        seenB[found - 1] = 1;
        atB[found - 1] = b0 + r;
      } else {
        seenB[found - 1] = 2;
      }
    }
    final pairs = <({int i, int j})>[
      for (var r = 0; r < aRuns; r++)
        if (seenB[r] != 0 && (repeated || seenA[r] == 1 && seenB[r] == 1))
          textInTable ? (i: a0 + r, j: atB[r]) : (i: atB[r], j: a0 + r),
    ];
    if (pairs.isEmpty) return none;
    if (!textInTable) pairs.sort((x, y) => x.i - y.i);
    return _withCompany(_longestRow(pairs));
  }

  List<({int i, int j})> _longestRow(List<({int i, int j})> pairs) {
    final ends = <int>[]; // the last pair of the best row of each length
    final before = Int32List(pairs.length);
    for (var p = 0; p < pairs.length; p++) {
      var lo = 0;
      var hi = ends.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (pairs[ends[mid]].j < pairs[p].j) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      before[p] = lo == 0 ? -1 : ends[lo - 1];
      if (lo == ends.length) {
        ends.add(p);
      } else {
        ends[lo] = p;
      }
    }
    final row = <({int i, int j})>[];
    for (var p = ends.last; p >= 0; p = before[p]) {
      row.add(pairs[p]);
    }
    return row.reversed.toList();
  }

  /// A single run far from all others is chance: it needs two more within 40
  /// words that are as far apart on both sides.
  WordPairs _withCompany(List<({int i, int j})> row) {
    final good = WordPairs();
    for (var p = 0; p < row.length; p++) {
      var near = 0;
      void look(int step) {
        for (var q = p + step; q >= 0 && q < row.length; q += step) {
          final di = (row[q].i - row[p].i).abs();
          if (di > 40 || near >= 2) return;
          if (((row[q].j - row[p].j).abs() - di).abs() <= 6) near++;
        }
      }

      look(-1);
      look(1);
      if (near >= 2) good.add(row[p].i, row[p].j);
    }
    return good;
  }

  // ------------------------------------------------------------ exactly

  int _score(int i, int j) {
    if (textIds[i] == heardIds[j]) return _same;
    final h = heardTokens[j];
    if (text.similar(i, heard, h)) return _similar;
    return text.isNumber(i) || heard.isNumber(h) ? _number : _different;
  }

  /// The best way to lay text [i0] to [i1] beside heard [j0] to [j1]. Words
  /// left over at an open end cost nothing: otherwise half a passage here and
  /// half there, where the text has it twice, would be as good as all of it in
  /// one place.
  void _exactly(int i0, int i1, int j0, int j1, bool openStart, bool openEnd) {
    final n = i1 - i0;
    final m = j1 - j0;
    final width = m + 1;
    final size = (n + 1) * width;
    _cellsLeft -= n * m;
    // For each cell: bits 0 and 1 where it comes from (0 both, 1 a word of the
    // text alone, 2 a word heard alone), 4 and 8 whether such a run goes on.
    if (_back.length < size) _back = Uint8List(size);
    final back = _back;
    final best = Int32List(width);
    final down = Int32List(width)..fillRange(0, width, _never);
    back[0] = 0;
    for (var j = 1; j <= m; j++) {
      best[j] = openStart ? 0 : -_open - _goOn * j;
      back[j] = j > 1 ? 2 | 8 : 2;
    }
    var endI = n;
    var endJ = m;
    var endValue = _never;
    for (var i = 1; i <= n; i++) {
      final row = i * width;
      var diagonal = best[0];
      var right = _never;
      best[0] = openStart ? 0 : -_open - _goOn * i;
      back[row] = i > 1 ? 1 | 4 : 1;
      for (var j = 1; j <= m; j++) {
        var from = 0;
        final d1 = down[j] - _goOn;
        final d2 = best[j] - _open - _goOn;
        if (d1 > d2) {
          from |= 4;
          down[j] = d1;
        } else {
          down[j] = d2;
        }
        final r1 = right - _goOn;
        final r2 = best[j - 1] - _open - _goOn;
        if (r1 > r2) {
          from |= 8;
          right = r1;
        } else {
          right = r2;
        }
        var value = diagonal + _score(i0 + i - 1, j0 + j - 1);
        var way = 0;
        if (down[j] > value) {
          value = down[j];
          way = 1;
        }
        if (right > value) {
          value = right;
          way = 2;
        }
        diagonal = best[j];
        best[j] = value;
        back[row + j] = from | way;
      }
      if (openEnd && best[m] > endValue) {
        endValue = best[m];
        endI = i;
      }
    }
    for (var j = 1; openEnd && j < m; j++) {
      if (best[j] > endValue) {
        endValue = best[j];
        endI = n;
        endJ = j;
      }
    }
    final found = WordPairs();
    var i = endI;
    var j = endJ;
    var state = 0; // 1 inside a run of text alone, 2 of heard alone
    while (i > 0 || j > 0) {
      final cell = back[i * width + j];
      final way = state != 0 ? state : cell & 3;
      if (way == 0) {
        i--;
        j--;
        if (_score(i0 + i, j0 + j) > 0) found.add(i0 + i, j0 + j);
      } else if (way == 1) {
        state = cell & 4 != 0 ? 1 : 0;
        i--;
      } else {
        state = cell & 8 != 0 ? 2 : 0;
        j--;
      }
    }
    var i2 = i0;
    var j2 = j0;
    for (var p = found.length - 1; p >= 0; p--) {
      _joined(i2, found.text[p], j2, found.heard[p]);
      _out.add(found.text[p], found.heard[p]);
      i2 = found.text[p] + 1;
      j2 = found.heard[p] + 1;
    }
    _joined(i2, i1, j2, j1);
  }

  /// Finds words written as one on one side and as two on the other ("to-day",
  /// "today") in a small hole.
  void _joined(int i0, int i1, int j0, int j1) {
    if (i1 - i0 > 6 || j1 - j0 > 6) return;
    var j = j0;
    for (var i = i0; i < i1; i++) {
      for (var k = j; k < j1; k++) {
        final h = heardTokens[k];
        // Tokens that follow each other in the list do so in [heard] too,
        // except where two parts that were listened to meet.
        final two = k + 1 < j1 && heardTokens[k + 1] == h + 1;
        final one = i + 1 < i1 && heard.sameAsPair(h, text, i);
        if (one || two && text.sameAsPair(i, heard, h)) {
          _out.add(i, k);
          if (one) i++;
          j = k + (one ? 1 : 2);
          break;
        }
      }
    }
  }
}
