/// Does a name occur in a text (add-book-summaries design D6 and D14)?
///
/// - Whole words, found by the word index's own rule ([forEachWordRun]):
///   "Ann" is not in "Anna". Case and accents do not count, with the folding
///   the search by listening uses.
/// - An apostrophe, straight or curly, ends the name ("Syme's", "James'",
///   "Ali'nin") except in "n't", so that "Don" is not in "don't". After one, a
///   name of three letters or more may begin ("d'Emma").
/// - The words of a longer name may be apart by spaces, a line break, a
///   hyphen or a full stop ("Dr. Bull", "Jean-Paul"), not by a comma or a
///   quotation mark.
/// - Scripts without spaces have no words to compare: there the characters of
///   the name must follow each other, whatever stands around them, and spaces,
///   line breaks and "・" between them do not count. So a short name is also
///   found inside a longer word. Katakana is the exception: a name is not
///   found inside a longer run of it ("アン" is not in "アンドレ").
/// - Korean puts particles behind a name without a space ("철수는"), so a
///   Korean name must begin a word but need not end it.
///
/// Other spellings, cases of a language and nicknames are not guessed.
library;

import '../companion/listening/folded_words.dart' show foldedUnitsOf;
import '../companion/position/word_index.dart' show forEachWordRun;

/// Where a text has a name: from [start] up to [end] in [runes], which are the
/// text as it is, with its soft hyphens and zero-width characters. A possessive
/// ending is not part of it.
typedef NamePlace = ({List<int> runes, int start, int end});

/// A text made ready for looking for many names with [NameQuery.placesIn].
final class FoldedText {
  /// Prepares [text].
  factory FoldedText(String text) {
    final origins = <int>[];
    final folded = _fold(text, origins);
    final runes = text.runes.toList(growable: false);
    // Folding leaves these out, and counts without them.
    final visible = [
      for (final (i, r) in runes.indexed)
        if (!_isInvisible(r)) i,
    ];
    return FoldedText._(folded, [for (final o in origins) visible[o]], runes);
  }

  FoldedText._(this._folded, this._origins, this._runes);

  final String _folded;

  /// For each unit of [_folded] the rune it comes from.
  final List<int> _origins;
  final List<int> _runes;
}

/// A name to look for.
final class NameQuery {
  /// Prepares [name].
  NameQuery(String name) : _name = _fold(name) {
    if (_name.isEmpty) return;
    _pattern = _patternOf(_name);
    final first = _name.codeUnitAt(0);
    final last = _name.codeUnitAt(_name.length - 1);
    _freeStart = _isSpaceless(first);
    _freeEnd = _isSpaceless(last) || _isHangul(last);
    _kanaStart = _isKatakana(first);
    _kanaEnd = _isKatakana(last);
    final firstWord = _name.indexOf(RegExp("[ \n']"));
    _afterApostrophe = (firstWord < 0 ? _name.length : firstWord) >= 3;
  }

  final String _name;
  Pattern _pattern = '';
  bool _freeStart = false;
  bool _freeEnd = false;
  bool _kanaStart = false;
  bool _kanaEnd = false;
  bool _afterApostrophe = false;

  /// The same for every way to write the name that finds the same places
  /// ("Dr. Bull", "dr bull").
  String get key => _name;

  /// Whether the name has no letter or digit: it occurs nowhere.
  bool get isEmpty => _name.isEmpty;

  /// Whether the name is long enough to look for by itself: two letters, or
  /// one of a script without spaces.
  bool get isLongEnough =>
      _name.codeUnits.any(_isSpaceless) ||
      _letter.allMatches(_name).length >= 2;

  /// Whether the name occurs in [text].
  bool occursIn(String text) {
    if (isEmpty || text.isEmpty) return false;
    return _matchesIn(_fold(text)).isNotEmpty;
  }

  /// Every place where [text] has the name.
  Iterable<NamePlace> placesIn(FoldedText text) => isEmpty
      ? const []
      : _matchesIn(text._folded).map(
          (at) => (
            runes: text._runes,
            start: text._origins[at.$1],
            end: text._origins[at.$2 - 1] + 1,
          ),
        );

  Iterable<(int, int)> _matchesIn(String folded) sync* {
    for (
      var i = folded.indexOf(_pattern);
      i >= 0;
      i = folded.indexOf(_pattern, i + 1)
    ) {
      final end = _pattern.matchAsPrefix(folded, i)!.end;
      if (_startsAt(folded, i) && _endsAt(folded, end)) yield (i, end);
    }
  }

  bool _startsAt(String folded, int at) {
    if (at == 0) return true;
    final before = folded.codeUnitAt(at - 1);
    if (_freeStart) return !_kanaStart || !_isKatakana(before);
    return before == _space ||
        before == _break ||
        _isSpaceless(before) ||
        (before == _apostrophe && _afterApostrophe);
  }

  bool _endsAt(String folded, int at) {
    if (at == folded.length) return true;
    final after = folded.codeUnitAt(at);
    if (_freeEnd) return !_kanaEnd || !_isKatakana(after);
    if (after == _apostrophe) {
      final isNot =
          folded.startsWith('t', at + 1) &&
          (at + 2 == folded.length ||
              folded.codeUnitAt(at + 2) == _space ||
              folded.codeUnitAt(at + 2) == _break);
      return !isNot;
    }
    return after == _space || after == _break || _isSpaceless(after);
  }
}

/// What to look for: the folded name itself, or, when it has characters of a
/// script without spaces, the same with a space allowed on each side of them.
Pattern _patternOf(String name) {
  if (!name.codeUnits.any(_isSpaceless)) return name;
  final out = StringBuffer();
  int? before;
  for (var i = 0; i < name.length; i++) {
    final unit = name.codeUnitAt(i);
    if (before != null) {
      final beside =
          _isSpaceless(before) ||
          _isSpaceless(unit == _space ? name.codeUnitAt(i + 1) : unit);
      if (beside && unit == _space) continue;
      if (beside) out.write(' ?');
    }
    // Only letters, digits, apostrophes, spaces and line feeds are left.
    out.writeCharCode(unit);
    before = unit;
  }
  return RegExp(out.toString());
}

final _letter = RegExp(r'\p{L}', unicode: true);

const _space = 0x20;
const _break = 0x0A;
const _apostrophe = 0x27;

/// Soft hyphens and zero-width characters, which split no word.
final RegExp _invisible = RegExp('[\u00AD\u200B-\u200D\u2060\uFEFF]');

bool _isInvisible(int rune) =>
    rune == 0xAD ||
    (rune >= 0x200B && rune <= 0x200D) ||
    rune == 0x2060 ||
    rune == 0xFEFF;

/// What may stand between the words of one name.
bool _isSoft(int rune) =>
    rune == 0x20 ||
    (rune >= 0x09 && rune <= 0x0D) ||
    rune == 0xA0 ||
    (rune >= 0x2000 && rune <= 0x200A) ||
    rune == 0x2028 ||
    rune == 0x202F ||
    rune == 0x3000 ||
    rune == 0x2E || // full stop
    rune == 0x2D ||
    rune == 0x2010 ||
    rune == 0x2011 || // hyphens
    rune == 0x30FB || // katakana middle dot
    _isApostrophe(rune);

bool _isApostrophe(int rune) =>
    rune == _apostrophe || rune == 0x2019 || rune == 0x02BC;

bool _isKatakana(int unit) =>
    unit >= 0x30A1 && unit <= 0x30FF && unit != 0x30FB;

bool _isHangul(int unit) => unit >= 0xAC00 && unit <= 0xD7A3;

/// Whether a UTF-16 unit belongs to a script written without spaces.
bool _isSpaceless(int unit) =>
    (unit >= 0x0E00 && unit <= 0x0EFF) || // Thai, Lao
    (unit >= 0x1000 && unit <= 0x109F) || // Myanmar
    (unit >= 0x1780 && unit <= 0x17FF) || // Khmer
    unit == 0x3005 ||
    unit == 0x3007 ||
    (unit >= 0x3041 && unit <= 0x30FF) || // kana
    (unit >= 0x3400 && unit <= 0x9FFF) ||
    (unit >= 0xF900 && unit <= 0xFAFF) ||
    (unit >= 0xD840 && unit <= 0xD8BF) || // Han beyond the first plane
    (unit >= 0xDC00 && unit <= 0xDFFF);

final Map<int, List<int>> _folds = {};

List<int> _unitsOf(int rune) {
  final known = _folds[rune];
  if (known != null) return known;
  final units = foldedUnitsOf(rune);
  if (_folds.length < 4096) _folds[rune] = units;
  return units;
}

/// The words of [text], folded: one space between words that may belong to
/// one name, a line feed where a name cannot go on, and an apostrophe where one
/// is inside a word. [origins] gets, for each unit of the result, the rune it
/// comes from.
String _fold(String text, [List<int>? origins]) {
  final out = StringBuffer();
  var end = 0;
  void note(int rune) {
    if (origins == null) return;
    while (origins.length < out.length) {
      origins.add(rune);
    }
  }

  forEachWordRun(text.replaceAll(_invisible, ''), (runes, from, to, _, _) {
    if (end > 0 && from > end) {
      var soft = true;
      for (var i = end; i < from && soft; i++) {
        soft = _isSoft(runes[i]);
      }
      out.writeCharCode(soft ? _space : _break);
      note(end);
    }
    for (var i = from; i < to; i++) {
      final r = runes[i];
      if (r >= 0x61 && r <= 0x7A) {
        out.writeCharCode(r);
      } else if (r >= 0x41 && r <= 0x5A) {
        out.writeCharCode(r + 0x20);
      } else if (_isApostrophe(r)) {
        out.writeCharCode(_apostrophe);
      } else if (r == 0x2E || r == 0x2C) {
        out.writeCharCode(_space);
      } else if (r < 0x80) {
        out.writeCharCode(r);
      } else {
        _unitsOf(r).forEach(out.writeCharCode);
      }
      note(i);
    }
    end = to;
  });
  return out.toString();
}
