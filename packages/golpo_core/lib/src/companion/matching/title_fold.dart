/// Unicode folding and tokenising of chapter titles. One pass over the code
/// points, linear time, no regular expressions on the input, never throws.
library;

import '../../../library/normalize.dart' show normalizeTitle;
import '../ingest/limits.dart';
import 'title_lexicon.dart';

/// Separator flags between two tokens.
abstract final class TitleSep {
  /// Only white space (or nothing) between the tokens.
  static const none = 0;

  /// A numbering separator: full stop, colon, semicolon, closing bracket,
  /// hyphen or any dash.
  static const numbering = 1;

  /// Any other punctuation (comma, slash, brackets, symbols).
  static const other = 2;

  /// Set together with [numbering] when the separator included a hyphen or
  /// dash ("4-5"; a full stop or colon does not set it).
  static const dash = 4;

  /// Set together with [other] when the separator included an ampersand.
  static const ampersand = 8;
}

/// A folded word or number of a title.
class TitleToken {
  /// Creates a token.
  const TitleToken(
    this.text, {
    this.value,
    this.sepAfter = TitleSep.none,
    this.suffixed = false,
  });

  /// Folded text: lower case, no diacritics, letters and digits only.
  final String text;

  /// The value when the token is a run of at most nine ASCII digits.
  final int? value;

  /// [TitleSep] flags of the separator after this token.
  final int sepAfter;

  /// True for "4th", "21st": digits plus an ordinal suffix.
  final bool suffixed;

  /// True when the token is a run of digits that has a value.
  bool get isNumber => value != null;

  /// A copy with other separator flags.
  TitleToken withSep(int sep) =>
      TitleToken(text, value: value, sepAfter: sep, suffixed: suffixed);
}

const _digitZeros = <int>[
  0x0660, 0x06F0, 0x07C0, 0x0966, 0x09E6, 0x0A66, 0x0AE6, 0x0B66, //
  0x0BE6, 0x0C66, 0x0CE6, 0x0D66, 0x0DE6, 0x0E50, 0x0ED0, 0x0F20,
  0x1040, 0x1090, 0x17E0, 0x1810, 0x1946, 0x19D0, 0x1A80, 0x1A90,
  0x1B50, 0x1BB0, 0x1C40, 0x1C50, 0xA620, 0xA8D0, 0xA900, 0xA9D0,
  0xA9F0, 0xAA50, 0xABF0,
];

const _romanSmall = <String>[
  'i', 'ii', 'iii', 'iv', 'v', 'vi', 'vii', 'viii', 'ix', 'x', 'xi', 'xii', //
  'l', 'c', 'd', 'm',
];

const _ligatures = <String>['ff', 'fi', 'fl', 'ffi', 'ffl', 'st', 'st'];

/// A compatibility fold of one code point (a small NFKC): the replacement
/// text, or null when the code point stays as it is.
String? _compat(int r) {
  if (r < 0x80) return null;
  if (r >= 0xFF01 && r <= 0xFF5E) return String.fromCharCode(r - 0xFEE0);
  if (r == 0x3000) return ' ';
  if (r == 0xB9) return '1';
  if (r == 0xB2) return '2';
  if (r == 0xB3) return '3';
  if (r >= 0x2070 && r <= 0x2079) return '${r - 0x2070}';
  if (r >= 0x2080 && r <= 0x2089) return '${r - 0x2080}';
  if (r >= 0x2460 && r <= 0x2473) return '${r - 0x2460 + 1}';
  if (r >= 0x2160 && r <= 0x216F) return _romanSmall[r - 0x2160];
  if (r >= 0x2170 && r <= 0x217F) return _romanSmall[r - 0x2170];
  if (r >= 0xFB00 && r <= 0xFB06) return _ligatures[r - 0xFB00];
  if (r == 0x2026) return '.';
  if (r >= 0x1D7CE && r <= 0x1D7FF) return '${(r - 0x1D7CE) % 10}';
  for (final zero in _digitZeros) {
    if (r >= zero && r <= zero + 9) return '${r - zero}';
  }
  return null;
}

bool _isDash(int r) =>
    r == 0x2D ||
    (r >= 0x2010 && r <= 0x2015) ||
    r == 0x2212 ||
    r == 0xFE58 ||
    r == 0xFE63 ||
    r == 0x2E3A ||
    r == 0x2E3B ||
    r == 0x058A ||
    r == 0x05BE;

/// Quotes and apostrophes vanish without splitting the word.
bool _isQuote(int r) =>
    r == 0x27 ||
    r == 0x22 ||
    r == 0x60 ||
    r == 0xB4 ||
    r == 0xAB ||
    r == 0xBB ||
    (r >= 0x2018 && r <= 0x201F) ||
    r == 0x2032 ||
    r == 0x2033 ||
    r == 0x2039 ||
    r == 0x203A;

/// Format characters, zero-width and bidirectional controls, variation
/// selectors and combining marks: dropped without splitting the word.
bool _isIgnorable(int r) =>
    r == 0xAD ||
    (r >= 0x0300 && r <= 0x036F) ||
    (r >= 0x1AB0 && r <= 0x1AFF) ||
    (r >= 0x1DC0 && r <= 0x1DFF) ||
    (r >= 0x20D0 && r <= 0x20FF) ||
    (r >= 0xFE20 && r <= 0xFE2F) ||
    (r >= 0xFE00 && r <= 0xFE0F) ||
    (r >= 0x200B && r <= 0x200F) ||
    (r >= 0x202A && r <= 0x202E) ||
    (r >= 0x2060 && r <= 0x206F) ||
    r == 0xFEFF ||
    r == 0x061C ||
    r == 0x180E ||
    (r >= 0xE0000 && r <= 0xE0FFF);

bool _isSpace(int r) =>
    r <= 0x20 ||
    (r >= 0x7F && r <= 0xA0) ||
    r == 0x1680 ||
    (r >= 0x2000 && r <= 0x200A) ||
    r == 0x2028 ||
    r == 0x2029 ||
    r == 0x202F ||
    r == 0x205F ||
    r == 0x3000;

bool _isAsciiAlnum(int r) =>
    (r >= 0x30 && r <= 0x39) ||
    (r >= 0x41 && r <= 0x5A) ||
    (r >= 0x61 && r <= 0x7A);

/// Symbols and punctuation outside ASCII (everything else counts as a
/// letter or digit of some script).
bool _isOtherSeparator(int r) {
  if (r < 0x80) return !_isAsciiAlnum(r);
  if (r <= 0xBF) return r != 0xAA && r != 0xB5 && r != 0xBA;
  return r == 0xD7 ||
      r == 0xF7 ||
      (r >= 0x2000 && r <= 0x206F) ||
      (r >= 0x20A0 && r <= 0x20CF) ||
      (r >= 0x2100 && r <= 0x215F) ||
      (r >= 0x2190 && r <= 0x2BFF) ||
      (r >= 0x2E00 && r <= 0x2E7F) ||
      (r >= 0x3001 && r <= 0x3004) ||
      (r >= 0x3008 && r <= 0x3020) ||
      (r >= 0xE000 && r <= 0xF8FF) ||
      (r >= 0xFE30 && r <= 0xFE6F) ||
      (r >= 0xFF5F && r <= 0xFF65) ||
      r == 0xFFFD ||
      (r >= 0x1F000 && r <= 0x1FAFF);
}

bool _isNumberingPunct(int r) =>
    r == 0x2E || r == 0x3A || r == 0x3B || r == 0x29 || r == 0x5D || _isDash(r);

const _suffixes = {'st', 'nd', 'rd', 'th'};

/// Folds [title] and splits it into tokens. At most
/// [CompanionTextLimits.maxMatchTitleChars] code points are read.
///
/// Rules: compatibility fold (full-width forms, Unicode digits, circled and
/// superscript digits, Roman numeral characters, ligatures), zero-width and
/// bidi controls and combining marks dropped, quotes and apostrophes dropped
/// inside words, every other punctuation and white space a word boundary,
/// lower case without diacritics (the library's folding table; Greek final
/// sigma and German sharp s folded the same way on every platform), letters
/// and digits split apart ("file01" is "file", "01").
List<TitleToken> tokeniseTitle(String title, TitleLexicon lexicon) {
  final raw = <(String, int)>[];
  final word = StringBuffer();
  var wordOpen = false;

  void closeWord() {
    if (!wordOpen) return;
    raw.add((word.toString(), 0));
    word.clear();
    wordOpen = false;
  }

  void addSep(int flag) {
    if (wordOpen) {
      closeWord();
    }
    if (raw.isNotEmpty) {
      final last = raw.last;
      raw[raw.length - 1] = (last.$1, last.$2 | flag);
    }
  }

  var count = 0;
  for (final original in title.runes) {
    if (count++ >= CompanionTextLimits.maxMatchTitleChars) break;
    final folded = _compat(original);
    if (folded == null) {
      _feed(original, word, closeWord, addSep, () => wordOpen = true);
    } else {
      for (final r in folded.runes) {
        _feed(r, word, closeWord, addSep, () => wordOpen = true);
      }
    }
  }
  closeWord();

  // A trailing file extension ("file01.mp3") goes before splitting.
  if (raw.length > 1) {
    final last = raw.last.$1;
    final prev = raw[raw.length - 2];
    if (lexicon.fileExtensions.contains(last.toLowerCase()) &&
        prev.$2 & TitleSep.numbering != 0) {
      raw.removeLast();
      raw[raw.length - 1] = (prev.$1, TitleSep.none);
    }
  }

  final tokens = <TitleToken>[];
  for (final (text, sepAfter) in raw) {
    final folded = normalizeTitle(text)
        .replaceAll('ς', 'σ')
        .replaceAll(' ', '');
    if (folded.isEmpty) continue;
    _expand(folded, sepAfter, tokens);
  }
  return tokens;
}

void _feed(
  int r,
  StringBuffer word,
  void Function() closeWord,
  void Function(int) addSep,
  void Function() openWord,
) {
  if (_isIgnorable(r) || _isQuote(r)) return;
  if (_isSpace(r)) {
    closeWord();
    return;
  }
  if (_isNumberingPunct(r)) {
    addSep(
      _isDash(r) ? TitleSep.numbering | TitleSep.dash : TitleSep.numbering,
    );
    return;
  }
  if (_isOtherSeparator(r)) {
    addSep(r == 0x26 ? TitleSep.other | TitleSep.ampersand : TitleSep.other);
    return;
  }
  word.writeCharCode(r);
  openWord();
}

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

void _expand(String text, int sepAfter, List<TitleToken> out) {
  // Digits with an ordinal suffix: one token.
  var d = 0;
  while (d < text.length && _isDigit(text.codeUnitAt(d))) {
    d++;
  }
  if (d > 0 && d <= 9 && _suffixes.contains(text.substring(d))) {
    out.add(
      TitleToken(
        text.substring(0, d),
        value: int.parse(text.substring(0, d)),
        sepAfter: sepAfter,
        suffixed: true,
      ),
    );
    return;
  }
  var start = 0;
  while (start < text.length) {
    final digit = _isDigit(text.codeUnitAt(start));
    var end = start + 1;
    while (end < text.length && _isDigit(text.codeUnitAt(end)) == digit) {
      end++;
    }
    final piece = text.substring(start, end);
    final last = end == text.length;
    out.add(
      TitleToken(
        piece,
        value: digit && piece.length <= 9 ? int.parse(piece) : null,
        sepAfter: last ? sepAfter : TitleSep.none,
      ),
    );
    start = end;
  }
}
