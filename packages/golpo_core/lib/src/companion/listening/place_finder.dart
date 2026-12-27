/// Looks for the heard words in ONE chapter: seeds first (which shifts of the
/// heard words against the text put many words on themselves), then an
/// alignment in a narrow band around the best few shifts.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'folded_words.dart';

const double _ln2 = 0.6931471805599453;

/// What disagreement costs, in bits (the scores are sums of "how surprising
/// is it that this word is here by chance", so they add up like bits).
const double _wrongWord = 2.5;
const double _extraWord = 2;
const double _numberStep = 0.5;

/// The most a single word can say, so that one rare name never decides.
const double _maxWordBits = 12;

/// How many places of a chapter are aligned.
const int _placesPerChapter = 12;

/// Shifts with fewer bits of equal words are not worth an alignment.
const double _leastVotes = 26;

/// The longest number, in words ("seventeen hundred and seventy-six").
const int _maxNumberWords = 7;

/// A place in the text that resembles what was heard.
final class Place {
  Place._({
    required this.chapter,
    required this.firstToken,
    required this.lastToken,
    required this.word,
    required this.lastHeard,
    required this.agreement,
    required this.agreeing,
    required this.coverage,
    required this._heard,
    required this._quality,
    required this._cost,
    required this._path,
    required this._shift,
  });

  /// The text chapter.
  final int chapter;

  /// The first and last token of the chapter that agree.
  final int firstToken;

  /// See [firstToken].
  final int lastToken;

  /// The counted word (1-based, in the chapter) of [lastToken].
  final int word;

  /// The heard token that agrees with [lastToken].
  final int lastHeard;

  /// The share of agreeing words between the first and the last one, in
  /// `[0, 1]`.
  final double agreement;

  /// How many heard tokens agree.
  final int agreeing;

  /// The share of all heard tokens between the first and the last agreeing
  /// one, in `[0, 1]`.
  final double coverage;

  final List<int> _heard;
  final List<double> _quality;
  final double _cost;

  // Text token per heard token, -1 where none; the band's middle.
  final Int32List _path;
  final int _shift;

  /// The evidence for this place in bits, with the word frequencies [heard]
  /// knows now: comparable between chapters.
  double bits(HeardProfile heard) {
    var sum = -_cost;
    for (var i = 0; i < _heard.length; i++) {
      sum += _quality[i] * heard.bitsOf(_heard[i]);
    }
    return sum;
  }
}

/// The heard words, with what the chapters read so far say about how common
/// each of them is. No list of common words, so it works in any language.
final class HeardProfile {
  /// A profile of [tokens]; [doubt] is what a wrong word costs per token, as a
  /// share of the full cost (below 1 where the recogniser was not sure).
  HeardProfile(this.tokens, this.doubt)
    : _token = _Lookup(tokens.length, tokens.hashOf),
      _seed = _Lookup(tokens.length, tokens.seedOf);

  /// The heard words.
  final FoldedWords tokens;

  /// See the constructor.
  final Float64List doubt;

  final _Lookup _token;
  final _Lookup _seed;
  var _seen = 0;

  /// Number of heard tokens.
  int get length => tokens.length;

  /// Different tokens.
  int get different => _token.keys;

  /// What it says, in bits, that heard token [i] is at some place of the text.
  double bitsOf(int i) => _token.bits(_token.keyOf[i], _seen);

  /// Counts the heard words in [text].
  void count(FoldedWords text) {
    _seen += text.length;
    for (var i = 0; i < text.length; i++) {
      final key = _token.find(text.hashOf(i));
      if (key >= 0) _token.counts[key]++;
    }
  }
}

/// A small open-addressed table from hash to the heard positions having it.
final class _Lookup {
  _Lookup(int length, int Function(int) hashOf)
    : keyOf = Int32List(length),
      _mask = _maskFor(length) {
    _slots = Int32List(_mask + 1)..fillRange(0, _mask + 1, -1);
    for (var i = 0; i < length; i++) {
      final h = hashOf(i);
      if (h == 0) {
        keyOf[i] = -1;
        continue;
      }
      var at = _spread(h) & _mask;
      while (_slots[at] >= 0 && _hashes[_slots[at]] != h) {
        at = (at + 1) & _mask;
      }
      if (_slots[at] < 0) {
        _slots[at] = _hashes.length;
        _hashes.add(h);
        positions.add([]);
        counts.add(0);
      }
      keyOf[i] = _slots[at];
      positions[_slots[at]].add(i);
    }
  }

  static int _maskFor(int length) {
    var size = 64;
    while (size < length * 8) {
      size *= 2;
    }
    return size - 1;
  }

  static int _spread(int h) => h ^ (h >> 11);

  final int _mask;
  late final Int32List _slots;
  final List<int> _hashes = [];

  /// The key of each position, -1 for none.
  final Int32List keyOf;

  /// The positions of each key.
  final List<List<int>> positions = [];

  /// How often each key was seen in the text.
  final List<int> counts = [];

  int get keys => _hashes.length;

  int find(int hash) {
    var at = _spread(hash) & _mask;
    while (true) {
      final key = _slots[at];
      if (key < 0) return -1;
      if (_hashes[key] == hash) return key;
      at = (at + 1) & _mask;
    }
  }

  double bits(int key, int seen) => math.min(
    _maxWordBits,
    math.log((seen + 100) / (counts[key] + 0.5)) / _ln2,
  );
}

/// The places of [text], chapter [chapter], that resemble [heard] most (not
/// sorted). [heard] must have counted [text] already.
List<Place> findPlaces(HeardProfile heard, FoldedWords text, int chapter) {
  final m = heard.length;
  final n = text.length;
  if (m == 0 || n == 0) return const [];

  // Seeds: every text token that was also heard votes for its shift
  // (text position minus heard position); shifts are grouped in small ranges
  // because a missing or doubled word moves the rest by one.
  final seeds = heard._seed;
  final hitAt = <int>[];
  final hitKey = <int>[];
  final counts = Int32List(seeds.keys);
  for (var i = 0; i < n; i++) {
    final seed = text.seedOf(i);
    if (seed == 0) continue;
    final key = seeds.find(seed);
    if (key < 0) continue;
    counts[key]++;
    hitAt.add(i);
    hitKey.add(key);
  }
  if (hitAt.isEmpty) return const [];
  final weights = Float64List(seeds.keys);
  for (var k = 0; k < weights.length; k++) {
    weights[k] = math.min(
      _maxWordBits,
      math.log((n + 100) / (counts[k] + 0.5)) / _ln2,
    );
  }
  final group = m <= 25 ? 2 : 3;
  final votes = Float64List(((n + m) >> group) + 2);
  for (var h = 0; h < hitAt.length; h++) {
    final weight = weights[hitKey[h]];
    final positions = seeds.positions[hitKey[h]];
    for (var p = 0; p < positions.length; p++) {
      votes[(hitAt[h] - positions[p] + m) >> group] += weight;
    }
  }

  // The strongest pairs of neighbouring groups.
  final best = <({int group, double votes})>[];
  for (var g = 0; g + 1 < votes.length; g++) {
    final v = votes[g] + votes[g + 1];
    if (v < _leastVotes) continue;
    if (best.length == _placesPerChapter && v <= best.last.votes) continue;
    final near = best.indexWhere((b) => g - b.group <= 1);
    if (near >= 0) {
      if (best[near].votes >= v) continue;
      best.removeAt(near);
    }
    var at = best.length;
    while (at > 0 && best[at - 1].votes < v) {
      at--;
    }
    best.insert(at, (group: g, votes: v));
    if (best.length > _placesPerChapter) best.removeLast();
  }

  final aligner = _Aligner(heard, text, chapter);
  final places = <Place>[];
  for (final b in best) {
    final shift = ((b.group + 1) << group) - m;
    final place = aligner.align(shift, null);
    if (place == null) continue;
    // Neighbouring bands find the same place.
    final same = places.indexWhere(
      (p) =>
          (p.lastToken - p.lastHeard - place.lastToken + place.lastHeard)
                  .abs() <=
              2 &&
          p.firstToken <= place.lastToken &&
          place.firstToken <= p.lastToken,
    );
    if (same < 0) {
      places.add(place);
    } else if (place.bits(heard) > places[same].bits(heard)) {
      places[same] = place;
    }
  }
  if (places.isEmpty) return places;
  // A refrain can repeat within one band, where the alignment only shows the
  // better one: look again beside the best place.
  final top = places.reduce((a, b) => b.bits(heard) > a.bits(heard) ? b : a);
  if (top.bits(heard) < _leastVotes) return places;
  final beside = aligner.align(top._shift, top._path);
  if (beside != null) places.add(beside);
  return places;
}

// How a cell of the alignment was reached. Numbers take 1 to 7 words:
// [_numberHeard] + k and [_numberInText] + k.
const int _start = 0;
const int _agree = 1;
const int _differ = 2;
const int _onlyHeard = 3;
const int _onlyInText = 4;
const int _heardJoined = 5;
const int _textJoined = 6;
const int _numberHeard = 10;
const int _numberInText = 20;

final class _Aligner {
  _Aligner(this.heard, this.text, this.chapter)
    : half = 12 + heard.length ~/ 8 {
    final m = heard.length;
    width = 2 * half + 1;
    scores = Float64List((m + 1) * width);
    steps = Uint8List((m + 1) * width);
    bits = Float64List(m);
    for (var i = 0; i < m; i++) {
      bits[i] = heard.bitsOf(i);
    }
  }

  final HeardProfile heard;
  final FoldedWords text;
  final int chapter;
  final int half;
  late final int width;
  late final Float64List scores;
  late final Uint8List steps;
  late final Float64List bits;

  // How much a word spelled almost alike counts: four letters are alike by
  // chance far more often than eight.
  double _likeness(int i) => heard.tokens.lettersOf(i) >= 7 ? 0.75 : 0.5;

  /// The best local alignment with shifts around [shift], or null. With
  /// [avoid] (a path of an earlier alignment) no word within three words of
  /// that path may agree.
  Place? align(int shift, Int32List? avoid) {
    final m = heard.length;
    final n = text.length;
    final h = heard.tokens;
    // Cell (i, c): i heard tokens and `i + base + c` text tokens consumed.
    final base = shift - half;
    scores.fillRange(0, scores.length, 0);
    steps.fillRange(0, steps.length, _start);
    var bestScore = 0.0;
    var bestCell = -1;
    for (var i = 1; i <= m; i++) {
      final heardNumber = h.isNumber(i - 1);
      for (var c = 0; c < width; c++) {
        final j = i + base + c;
        if (j < 1 || j > n) continue;
        final cell = i * width + c;
        final t = j - 1;
        final allowed =
            avoid == null ||
            avoid[i - 1] < 0 ||
            (avoid[i - 1] - t > 3 || t - avoid[i - 1] > 3);
        var score = 0.0;
        var step = _start;

        void offer(double value, int how) {
          if (value > score) {
            score = value;
            step = how;
          }
        }

        final diagonal = scores[cell - width];
        if (allowed && h.same(i - 1, text, t)) {
          offer(diagonal + bits[i - 1], _agree);
        } else if (diagonal > 0 || allowed) {
          if (allowed && h.similar(i - 1, text, t)) {
            offer(diagonal + bits[i - 1] * _likeness(i - 1), _agree);
          }
          final number = heardNumber || text.isNumber(t);
          offer(
            diagonal - (number ? _numberStep : _wrongWord * heard.doubt[i - 1]),
            _differ,
          );
        }
        if (c + 1 < width) {
          offer(
            scores[cell - width + 1] - _extraWord * heard.doubt[i - 1],
            _onlyHeard,
          );
        }
        if (c > 0) offer(scores[cell - 1] - _extraWord, _onlyInText);
        if (allowed) {
          // "today" heard, "to-day" printed; and the other way round.
          if (c > 0 && j >= 2 && h.sameAsPair(i - 1, text, t - 1)) {
            offer(scores[cell - width - 1] + bits[i - 1], _heardJoined);
          }
          if (i >= 2 && c + 1 < width && text.sameAsPair(t, h, i - 2)) {
            offer(
              scores[cell - 2 * width + 1] + (bits[i - 1] + bits[i - 2]) / 2,
              _textJoined,
            );
          }
        }
        if (heardNumber) {
          for (var k = 2; k <= _maxNumberWords && c - k + 1 >= 0; k++) {
            offer(
              scores[cell - width - k + 1] - _numberStep * k,
              _numberHeard + k,
            );
          }
        }
        if (text.isNumber(t)) {
          for (
            var k = 2;
            k <= _maxNumberWords && i >= k && c + k - 1 < width;
            k++
          ) {
            offer(
              scores[cell - k * width + k - 1] - _numberStep * k,
              _numberInText + k,
            );
          }
        }
        scores[cell] = score;
        steps[cell] = step;
        if (score > bestScore) {
          bestScore = score;
          bestCell = cell;
        }
      }
    }
    if (bestCell < 0) return null;
    return _trace(bestCell, base, shift);
  }

  Place _trace(int end, int base, int shift) {
    final path = Int32List(heard.length)..fillRange(0, heard.length, -1);
    final agreeing = <int>[];
    final quality = <double>[];
    var cost = 0.0;
    // Tokens that are part of a number say nothing either way.
    var neutralHeard = 0;
    var neutralText = 0;
    var agreeingText = 0;
    var i = end ~/ width;
    var c = end % width;
    final lastHeard = i - 1;
    final lastToken = i + base + c - 1;
    while (i > 0) {
      final cell = i * width + c;
      final step = steps[cell];
      if (step == _start) break;
      final t = i + base + c - 1;
      final doubt = heard.doubt[i - 1];
      switch (step) {
        case _agree:
          path[i - 1] = t;
          agreeing.add(i - 1);
          agreeingText++;
          quality.add(heard.tokens.same(i - 1, text, t) ? 1 : _likeness(i - 1));
          i--;
        case _differ:
          path[i - 1] = t;
          if (heard.tokens.isNumber(i - 1) || text.isNumber(t)) {
            cost += _numberStep;
            neutralHeard++;
            neutralText++;
          } else {
            cost += _wrongWord * doubt;
          }
          i--;
        case _onlyHeard:
          cost += _extraWord * doubt;
          i--;
          c++;
        case _onlyInText:
          cost += _extraWord;
          c--;
        case _heardJoined:
          path[i - 1] = t;
          agreeing.add(i - 1);
          quality.add(1);
          agreeingText += 2;
          i--;
          c--;
        case _textJoined:
          path[i - 1] = t;
          path[i - 2] = t;
          agreeing
            ..add(i - 1)
            ..add(i - 2);
          quality
            ..add(0.5)
            ..add(0.5);
          agreeingText++;
          i -= 2;
          c++;
        case > _numberInText:
          final k = step - _numberInText;
          cost += _numberStep * k;
          neutralHeard += k;
          neutralText++;
          i -= k;
          c += k - 1;
        default:
          final k = step - _numberHeard;
          cost += _numberStep * k;
          neutralHeard++;
          neutralText += k;
          i--;
          c -= k - 1;
      }
    }
    final firstToken = i + base + c;
    final heardSpan = lastHeard - i + 1 - neutralHeard;
    final textSpan = lastToken - firstToken + 1 - neutralText;
    final agreement = heardSpan <= 0 || textSpan <= 0
        ? 0.0
        : math.min(agreeing.length / heardSpan, agreeingText / textSpan);
    return Place._(
      chapter: chapter,
      firstToken: firstToken,
      lastToken: lastToken,
      word: text.wordOf(lastToken),
      lastHeard: lastHeard,
      agreement: agreement,
      agreeing: agreeing.length,
      coverage: (lastHeard - i + 1) / heard.length,
      heard: agreeing,
      quality: quality,
      cost: cost,
      path: path,
      shift: shift,
    );
  }
}
