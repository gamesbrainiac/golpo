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

/// One paragraph as [detectTxtHeadings] sees it: the TXT converter's
/// paragraphs, and the top-level blocks of a MOBI 6 book (task 2.8).
abstract interface class TxtParagraph {
  /// The lines of the paragraph; empty for a block that can never be a
  /// heading (an image, a list, a table).
  List<String> get lines;

  /// Blank lines above the paragraph.
  int get blankBefore;

  /// Words in the paragraph.
  int get words;
}

/// A chapter heading the detector kept.
final class TxtHeading {
  TxtHeading(this.paragraph, this.title, this.subHeadings) : text = title;

  /// Index of the heading paragraph.
  final int paragraph;

  /// The chapter title (with merged sub headings).
  String title;

  /// The heading line itself (the title also holds merged sub headings).
  final String text;
  final List<TxtHeading> subHeadings;
}

final RegExp _cleanSpaces = RegExp(r'\s+');

String _cleanLine(String s) => s.replaceAll(_cleanSpaces, ' ').trim();

/// The chapter headings among [paras] (design D6): scored candidates
/// ([scoreHeading]) without repeated running headers, a run of close
/// candidates read as a table of contents (its paragraphs are added to
/// [tocParagraphs] and only its last entry is kept), a part heading merged
/// with the heading right below it, and candidates too close to the previous
/// one dropped.
List<TxtHeading> detectTxtHeadings(
  List<TxtParagraph> paras,
  Set<int> tocParagraphs,
) {
  final cands = <TxtHeadingCandidate>[];
  for (var i = 0; i < paras.length; i++) {
    final p = paras[i];
    if (p.lines.isEmpty || p.lines.length > 2) continue;
    final line = _cleanLine(p.lines[0]);
    String? sub;
    if (p.lines.length == 2) {
      sub = _cleanLine(p.lines[1]);
      if (sub.length > 60 || sub.endsWith(',') || sub.endsWith(';')) continue;
    }
    final c = scoreHeading(
      paragraph: i,
      line: line,
      subtitle: sub,
      blankBefore: p.blankBefore,
      nextWords: i + 1 < paras.length ? paras[i + 1].words : 0,
    );
    // A two-line paragraph is only a heading when the second line was used as
    // a subtitle (a bare keyword or numeral); otherwise it is prose.
    if (c != null && (sub == null || c.title.length > line.length)) {
      cands.add(c);
    }
  }
  if (cands.isEmpty) return const [];

  // Repeated running headers: the same non-keyword line three or more times.
  final counts = <String, int>{};
  for (final c in cands) {
    if (c.kind != TxtHeadingKind.keywordOrdinal) {
      counts[c.key] = (counts[c.key] ?? 0) + 1;
    }
  }
  final kept = [
    for (final c in cands)
      if (c.kind == TxtHeadingKind.keywordOrdinal || (counts[c.key] ?? 0) < 3)
        c,
  ];

  // Words of body text between candidate i and i + 1.
  int gap(int a, int b) {
    var w = 0;
    for (var i = kept[a].paragraph + 1; i < kept[b].paragraph; i++) {
      w += paras[i].words;
    }
    return w;
  }

  // Table of contents: runs of close candidates; keep only the last.
  final afterToc = <TxtHeadingCandidate>[];
  var i = 0;
  while (i < kept.length) {
    var j = i;
    while (j + 1 < kept.length &&
        gap(j, j + 1) < CompanionTextLimits.txtMinChapterWords) {
      j++;
    }
    final len = j - i + 1;
    var repeats = false;
    final seen = <String>{};
    for (var k = i; k <= j; k++) {
      final f = kept[k].family.isEmpty ? kept[k].kind.name : kept[k].family;
      if (!seen.add(f)) repeats = true;
    }
    if (len >= 4 || (len == 3 && repeats)) {
      for (var k = i; k < j; k++) {
        tocParagraphs.add(kept[k].paragraph);
      }
      afterToc.add(kept[j]);
    } else {
      for (var k = i; k <= j; k++) {
        afterToc.add(kept[k]);
      }
    }
    i = j + 1;
  }

  // Spacing: merge a part or book heading with the one right below it; drop
  // other candidates that come too soon after the previous one.
  final out = <TxtHeading>[];
  TxtHeadingCandidate? prev;
  for (final c in afterToc) {
    if (prev == null) {
      out.add(TxtHeading(c.paragraph, c.title, []));
      prev = c;
      continue;
    }
    var w = 0;
    for (var k = prev.paragraph + 1; k < c.paragraph; k++) {
      w += paras[k].words;
    }
    if (w == 0 && prev.rank < c.rank) {
      out.last.subHeadings.add(TxtHeading(c.paragraph, c.title, []));
      prev = c;
    } else if (w >= CompanionTextLimits.txtMinChapterWords) {
      out.add(TxtHeading(c.paragraph, c.title, []));
      prev = c;
    }
  }
  for (final h in out) {
    for (final s in h.subHeadings) {
      h.title = '${h.title}: ${s.title}';
    }
  }
  return out;
}
