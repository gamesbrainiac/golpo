/// Scored chapter heading detection for TXT (add-companion-texts design D6:
/// "a scored line classifier"). Pure functions over one paragraph.
library;

import '../ingest/limits.dart';

/// How a heading line was recognised.
enum TxtHeadingKind { keywordOrdinal, special, numeral, capitals }

/// A paragraph the scorer accepted as a possible chapter heading.
final class TxtHeadingCandidate {
  const TxtHeadingCandidate({
    required this.paragraph,
    required this.title,
    required this.kind,
    required this.family,
    required this.rank,
    required this.score,
    required this.key,
  });

  /// Index of the paragraph in the body.
  final int paragraph;

  /// The cleaned title (whitespace collapsed, not yet length limited).
  final String title;

  final TxtHeadingKind kind;

  /// The keyword (`chapter`, `part`, ...) or an empty string.
  final String family;

  /// Nesting rank: 1 for part, book and volume, 2 for everything else.
  final int rank;

  final int score;

  /// Normalised text for the repeated-running-header test.
  final String key;
}

const _keywords = {
  'chapter',
  'book',
  'part',
  'section',
  'volume',
  'canto',
  'letter',
  'act',
  'scene',
  'stave',
};

const _highRank = {'part', 'book', 'volume'};

const _special = {
  'prologue',
  'epilogue',
  'introduction',
  'preface',
  'foreword',
  'afterword',
  'conclusion',
  'appendix',
  'interlude',
};

const _numberWords = {
  'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', //
  'ten', 'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen', 'sixteen',
  'seventeen', 'eighteen', 'nineteen', 'twenty', 'thirty', 'forty', 'fifty',
  'sixty', 'seventy', 'eighty', 'ninety', 'hundred', 'first', 'second',
  'third', 'fourth', 'fifth', 'sixth', 'seventh', 'eighth', 'ninth', 'tenth',
  'eleventh', 'twelfth', 'last', 'final',
};

final RegExp _keywordLine = RegExp(r'^([A-Za-z]+)\s+([A-Za-z0-9]+)(.*)$');
final RegExp _romanValid = RegExp(
  r'^M{0,3}(CM|CD|D?C{0,3})(XC|XL|L?X{0,3})(IX|IV|V?I{0,3})$',
);
final RegExp _digits = RegExp(r'^\d{1,4}$');
final RegExp _numberedTitle = RegExp(
  r'^([IVXLCDM]{1,8}|\d{1,4})[.)]\s+(\S.*)$',
);
final RegExp _separator = RegExp(r'^[.:\-–—)]');

bool _isRoman(String s) => s.isNotEmpty && _romanValid.hasMatch(s);

bool _isOrdinal(String token) =>
    _digits.hasMatch(token) ||
    _isRoman(token.toUpperCase()) ||
    _numberWords.contains(token.toLowerCase());

bool _hasLower(String s) => s != s.toUpperCase();

int _wordCount(String s) => s.isEmpty ? 0 : ' '.allMatches(s).length + 1;

/// Scores [line] (cleaned, one line) and returns a candidate when it reaches
/// the threshold; [blankBefore] counts the blank lines above its paragraph and
/// [nextWords] the words of the paragraph below (0 when none).
///
/// [subtitle] is the second line of a two-line heading paragraph (cleaned),
/// or null. It is joined to the title of a bare "CHAPTER I" or bare numeral.
TxtHeadingCandidate? scoreHeading({
  required int paragraph,
  required String line,
  required String? subtitle,
  required int blankBefore,
  required int nextWords,
}) {
  if (line.isEmpty ||
      line.length > CompanionTextLimits.txtMaxHeadingLineChars) {
    return null;
  }
  final last = line[line.length - 1];
  if (last == ',' || last == ';') return null;

  final short = line.length <= 40 ? 1 : 0;
  final isolated = blankBefore >= 2 ? 1 : 0;
  final body = nextWords >= 12 ? 1 : 0;

  TxtHeadingCandidate? make(
    TxtHeadingKind kind,
    int score,
    String title, {
    String family = '',
    int rank = 2,
    String? key,
  }) {
    if (score < CompanionTextLimits.txtHeadingThreshold) return null;
    return TxtHeadingCandidate(
      paragraph: paragraph,
      title: title,
      kind: kind,
      family: family,
      rank: rank,
      score: score,
      key: key ?? title.toLowerCase(),
    );
  }

  String joinSub(String title) {
    if (subtitle == null) return title;
    return '$title $subtitle';
  }

  // Keyword plus ordinal: "CHAPTER I.", "Part Two", "Book 3: Title".
  final km = _keywordLine.firstMatch(line);
  if (km != null) {
    final word = km.group(1)!.toLowerCase();
    final token = km.group(2)!;
    if (_keywords.contains(word) && _isOrdinal(token)) {
      final rest = (km.group(3) ?? '').trimLeft();
      final raw = km.group(3) ?? '';
      var ok = false;
      if (rest.isEmpty) {
        ok = true;
      } else if (_separator.hasMatch(rest)) {
        final after = rest.replaceFirst(RegExp(r'^[.:\-–—)]+\s*'), '');
        final sentence = _wordCount(after) >= 10 && after.endsWith('.');
        ok = !sentence && (after.isEmpty || after.length <= 70);
      } else if (raw.startsWith(RegExp(r'\s'))) {
        final upper = !_hasLower(line);
        ok =
            upper ||
            (RegExp(r'^[A-Z0-9]').hasMatch(rest) &&
                _wordCount(rest) <= 8 &&
                !rest.endsWith('.'));
      }
      if (!ok) return null;
      final bare = rest.isEmpty || RegExp(r'^[.:\-–—)]+$').hasMatch(rest);
      final title = bare && subtitle != null ? joinSub(line) : line;
      return make(
        TxtHeadingKind.keywordOrdinal,
        6,
        title,
        family: word,
        rank: _highRank.contains(word) ? 1 : 2,
      );
    }
  }

  // Standalone keyword: "PROLOGUE", "Introduction.".
  final plain = line.replaceAll(RegExp(r'[.:!]+$'), '').trim();
  if (_special.contains(plain.toLowerCase())) {
    return make(
      TxtHeadingKind.special,
      4 + short + isolated + body,
      line,
      family: plain.toLowerCase(),
    );
  }

  // Bare numeral: "XII." or "12".
  final bareNum = line.replaceAll(RegExp(r'[.)]$'), '');
  if (_isRoman(bareNum) || _digits.hasMatch(bareNum)) {
    return make(
      TxtHeadingKind.numeral,
      3 + short + body + isolated,
      subtitle == null ? line : joinSub(line),
      key: bareNum,
    );
  }

  // Numbered title: "IV. The Storm", "12. Departure".
  final nm = _numberedTitle.firstMatch(line);
  if (nm != null) {
    final rest = nm.group(2)!;
    if (RegExp(r'^[A-Z0-9]').hasMatch(rest) &&
        _wordCount(rest) <= 10 &&
        !rest.endsWith('.')) {
      return make(TxtHeadingKind.numeral, 3 + short + isolated + body, line);
    }
    return null;
  }

  // All capitals, short, isolated.
  if (!_hasLower(line) && line.length <= 60) {
    final letters = RegExp(r'\p{L}', unicode: true).allMatches(line).length;
    if (letters >= 3 && letters * 2 >= line.length) {
      final key = line.toLowerCase().replaceAll(
        RegExp(r'[^\p{L}]', unicode: true),
        '',
      );
      return make(
        TxtHeadingKind.capitals,
        3 + short + isolated + body - (last == '.' ? 2 : 0),
        line,
        key: key,
      );
    }
  }
  return null;
}
