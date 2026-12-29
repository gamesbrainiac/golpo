/// The words of a text folded for comparison and numbered as the word index
/// numbers them.
library;

import 'dart:typed_data';

import '../../../library/normalize.dart' show normalizeTitle;
import '../position/word_index.dart';

final RegExp _numeric = RegExp(r'\p{N}', unicode: true);

/// Folded words, stored flat (no string per word): built for one chapter,
/// used, and dropped.
///
/// A token is a word, except in scripts written without spaces, where it is
/// one character (a Thai run counts one word per three characters, and a
/// recogniser need not start its runs where the text does).
final class FoldedWords {
  var _chars = Uint16List(1024);
  var _starts = Int32List(256);
  var _hashes = Int32List(256);
  var _seeds = Int32List(256);
  var _words = Int32List(256);
  var _flags = Uint8List(256);
  var _charCount = 0;

  /// Number of tokens.
  int length = 0;

  /// Counted words so far; equals `countWords` over the added texts.
  int words = 0;

  // Per code point beyond ASCII: its folded UTF-16 units, first element 1
  // when it is a number.
  final Map<int, List<int>> _folds = {};

  static const _isNumber = 1;
  static const _isCharacter = 2;

  /// The hash of token [i].
  int hashOf(int i) => _hashes[i];

  /// What token [i] is looked up by: its hash, or for a one-character token
  /// the hash of it and the one or two before (a single character is too
  /// common to say where one is); 0 when it has none.
  int seedOf(int i) => _seeds[i];

  /// The number of the counted word holding token [i], 1-based.
  int wordOf(int i) => _words[i];

  /// Whether token [i] has a digit in it. Recognisers write "1865" for
  /// "eighteen sixty-five" in every language, so numbers are never held
  /// against a place.
  bool isNumber(int i) => _flags[i] & _isNumber != 0;

  /// Whether token [i] is one character of a script without spaces.
  bool isCharacter(int i) => _flags[i] & _isCharacter != 0;

  int _lengthOf(int i) =>
      (i + 1 < length ? _starts[i + 1] : _charCount) - _starts[i];

  /// Folds and adds the words of [text]; [onWord], when given, is told how
  /// many tokens it added.
  void add(String text) {
    forEachWordRun(text, (runes, start, end, kind, count) {
      if (kind == WordRunKind.word) {
        words++;
        _open();
        for (var i = start; i < end; i++) {
          _foldInto(runes[i]);
        }
        _close(0);
      } else {
        final context = kind == WordRunKind.ideograph ? 1 : 2;
        for (var i = start; i < end; i++) {
          _open();
          _words[length] = words + 1 + (i - start) ~/ 3;
          _foldInto(runes[i]);
          _close(context);
        }
        words += count;
      }
    });
  }

  void _open() {
    if (length == _starts.length) {
      final n = length * 2;
      _starts = Int32List(n)..setAll(0, _starts);
      _hashes = Int32List(n)..setAll(0, _hashes);
      _seeds = Int32List(n)..setAll(0, _seeds);
      _words = Int32List(n)..setAll(0, _words);
      _flags = Uint8List(n)..setAll(0, _flags);
    }
    _starts[length] = _charCount;
    _words[length] = words;
    _flags[length] = 0;
  }

  void _put(int unit) {
    if (_charCount == _chars.length) {
      _chars = Uint16List(_charCount * 2)..setAll(0, _chars);
    }
    _chars[_charCount++] = unit;
  }

  void _foldInto(int r) {
    if (r < 0x80) {
      if (r >= 0x61 && r <= 0x7a) {
        _put(r);
      } else if (r >= 0x41 && r <= 0x5a) {
        _put(r + 0x20);
      } else if (r >= 0x30 && r <= 0x39) {
        _put(r);
        _flags[length] |= _isNumber;
      }
      return; // Apostrophes, full stops and commas inside a word vanish.
    }
    final fold = _folds[r] ??= _foldOf(r);
    _flags[length] |= fold[0];
    for (var i = 1; i < fold.length; i++) {
      _put(fold[i]);
    }
  }

  // [context]: 0 for a word, else how many characters before it a
  // one-character token needs for its seed.
  void _close(int context) {
    var h = 0;
    for (var i = _starts[length]; i < _charCount; i++) {
      h = (h * 31 + _chars[i] + 1) & 0x3fffffff;
    }
    if (h == 0) h = 1;
    _hashes[length] = h;
    if (context == 0) {
      _seeds[length] = h;
    } else {
      _flags[length] |= _isCharacter;
      var seed = h;
      for (var k = 1; k <= context; k++) {
        if (length - k < 0 || !isCharacter(length - k)) {
          seed = 0;
          break;
        }
        seed = (seed * 1000003 + _hashes[length - k]) & 0x3fffffff;
      }
      _seeds[length] = seed;
    }
    length++;
  }

  /// Whether token [i] equals token [j] of [other].
  bool same(int i, FoldedWords other, int j) {
    if (_hashes[i] != other._hashes[j]) return false;
    final n = _lengthOf(i);
    if (n != other._lengthOf(j)) return false;
    final a = _starts[i];
    final b = other._starts[j];
    for (var k = 0; k < n; k++) {
      if (_chars[a + k] != other._chars[b + k]) return false;
    }
    return true;
  }

  /// Whether token [i] equals tokens [j] and [j] + 1 of [other] written
  /// together ("today", "to-day").
  bool sameAsPair(int i, FoldedWords other, int j) {
    if (isCharacter(i) || j < 0 || j + 1 >= other.length) return false;
    if (other.isCharacter(j) || other.isCharacter(j + 1)) return false;
    final n = _lengthOf(i);
    if (n < 3 || n != other._lengthOf(j) + other._lengthOf(j + 1)) {
      return false;
    }
    final a = _starts[i];
    final b = other._starts[j];
    for (var k = 0; k < n; k++) {
      if (_chars[a + k] != other._chars[b + k]) return false;
    }
    return true;
  }

  /// Whether token [i] is spelled almost like token [j] of [other]: one
  /// letter in four may differ ("colour" and "color", "Catharine" and
  /// "Catherine"). Never for numbers, one-character tokens or words under
  /// four letters. No language's spelling rules are built in.
  bool similar(int i, FoldedWords other, int j) {
    if ((_flags[i] | other._flags[j]) != 0) return false;
    final n = _lengthOf(i);
    final m = other._lengthOf(j);
    final shorter = n < m ? n : m;
    if (shorter < 4) return false;
    final allowed = shorter >= 12 ? 3 : shorter ~/ 4;
    if (n - m > allowed || m - n > allowed) return false;
    var a = _starts[i];
    var b = other._starts[j];
    var aEnd = a + n;
    var bEnd = b + m;
    // What both share at the ends does not need the table.
    while (a < aEnd && b < bEnd && _chars[a] == other._chars[b]) {
      a++;
      b++;
    }
    while (a < aEnd && b < bEnd && _chars[aEnd - 1] == other._chars[bEnd - 1]) {
      aEnd--;
      bEnd--;
    }
    final rows = aEnd - a;
    final columns = bEnd - b;
    if (rows == 0 || columns == 0) return rows + columns <= allowed;
    if (allowed == 1) return rows == 1 && columns == 1;
    if (rows + columns == n + m) return false;
    if (rows > 12 || columns > 12) return false;
    var row = [for (var c = 0; c <= columns; c++) c];
    for (var r = 1; r <= rows; r++) {
      final next = List.filled(columns + 1, r);
      var least = r;
      for (var c = 1; c <= columns; c++) {
        final change =
            row[c - 1] + (_chars[a + r - 1] == other._chars[b + c - 1] ? 0 : 1);
        final gap = (row[c] < next[c - 1] ? row[c] : next[c - 1]) + 1;
        next[c] = change < gap ? change : gap;
        if (next[c] < least) least = next[c];
      }
      if (least > allowed) return false;
      row = next;
    }
    return row[columns] <= allowed;
  }

  /// Number of letters of token [i].
  int lettersOf(int i) => _lengthOf(i);
}

/// The UTF-16 units [rune] is compared by: lower case, without accents.
List<int> foldedUnitsOf(int rune) => _foldOf(rune).sublist(1);

/// The folded units of [r], after an entry saying whether it is a number.
List<int> _foldOf(int r) {
  final text = String.fromCharCode(r);
  final number = _numeric.hasMatch(text) ? 1 : 0;
  if (_isAccentMark(r)) return const [0];
  final digit = _digitValue(r);
  if (digit != null) return [1, 0x30 + digit];
  final base = _baseLetter(r);
  return [number, ...normalizeTitle(base ?? text).codeUnits];
}

/// Marks a book may print and a recogniser leaves out: combining accents,
/// Hebrew points, Arabic vowel signs. Vowel signs of other scripts are
/// letters in all but name and stay.
bool _isAccentMark(int r) =>
    (r >= 0x0300 && r <= 0x036F) ||
    (r >= 0x0591 && r <= 0x05C7) ||
    (r >= 0x064B && r <= 0x065F) ||
    r == 0x0670 ||
    (r >= 0x06D6 && r <= 0x06ED);

/// Decimal digits a book may use where a recogniser writes ASCII ones:
/// Arabic, Persian, Devanagari, Bengali and full-width.
int? _digitValue(int r) {
  for (final zero in const [0x0660, 0x06F0, 0x0966, 0x09E6, 0xFF10]) {
    if (r >= zero && r <= zero + 9) return r - zero;
  }
  return null;
}

/// Accented letters the library's folding table does not have (it only covers
/// what titles sort by): Greek, Cyrillic, Romanian and Vietnamese.
String? _baseLetter(int r) {
  if (r >= 0x1EA0 && r <= 0x1EF9) {
    if (r <= 0x1EB7) return 'a';
    if (r <= 0x1EC7) return 'e';
    if (r <= 0x1ECB) return 'i';
    if (r <= 0x1EE3) return 'o';
    if (r <= 0x1EF1) return 'u';
    return 'y';
  }
  return switch (r) {
    0x0386 || 0x03AC => 'α',
    0x0388 || 0x03AD => 'ε',
    0x0389 || 0x03AE => 'η',
    0x038A || 0x03AA || 0x03AF || 0x03CA || 0x0390 => 'ι',
    0x038C || 0x03CC => 'ο',
    0x038E || 0x03AB || 0x03CD || 0x03CB || 0x03B0 => 'υ',
    0x038F || 0x03CE => 'ω',
    0x03C2 => 'σ',
    0x0401 || 0x0451 => 'е',
    0x01A0 || 0x01A1 => 'o',
    0x01AF || 0x01B0 => 'u',
    0x0218 || 0x0219 => 's',
    0x021A || 0x021B => 't',
    0x2019 => '',
    _ => null,
  };
}
