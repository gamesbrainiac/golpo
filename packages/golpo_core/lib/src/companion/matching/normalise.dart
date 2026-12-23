/// Chapter title normalisation (add-companion-texts task 3.2, design D5
/// step 1): Unicode fold, noise words, digits, number words and Roman
/// numerals turned into ordinals.
///
/// Pure, deterministic (no locale), linear in the length of the title (at
/// most [CompanionTextLimits.maxMatchTitleChars] code points are read), never
/// throws.
library;

import '../ingest/limits.dart';
import 'title_fold.dart';
import 'title_lexicon.dart';

/// How a numeral was written.
enum NumeralForm {
  /// "4", "04", "４", "٤".
  digits,

  /// "4th", "21st".
  digitsSuffix,

  /// "four", "twenty-one", "one hundred and five".
  words,

  /// "fourth", "the twenty-first".
  ordinalWords,

  /// "IV", "xii".
  roman,
}

/// One numeral found in a title.
class TitleOrdinal {
  /// Creates an ordinal.
  const TitleOrdinal(this.kind, this.value, this.form, {this.rangeEnd});

  /// What is numbered.
  final OrdinalKind kind;

  /// The number.
  final int value;

  /// How it was written.
  final NumeralForm form;

  /// The last number of a range ("Chapters 4-5" is [value] 4, [rangeEnd]
  /// 5): the title is read as starting at [value]. Null for a single number.
  final int? rangeEnd;

  @override
  bool operator ==(Object other) =>
      other is TitleOrdinal &&
      other.kind == kind &&
      other.value == value &&
      other.form == form &&
      other.rangeEnd == rangeEnd;

  @override
  int get hashCode => Object.hash(kind, value, form, rangeEnd);

  @override
  String toString() =>
      '${kind.name} $value${rangeEnd == null ? '' : '-$rangeEnd'} '
      '(${form.name})';
}

/// A normalised chapter title.
class NormalisedTitle {
  const NormalisedTitle._(this.ordinals, this.nameTokens, this._romanCandidate);

  /// The numerals in the order they were written.
  final List<TitleOrdinal> ordinals;

  /// The remaining words, folded, without noise words and keywords.
  final List<String> nameTokens;

  /// A Roman numeral at the start that was read as a word because nothing
  /// made it a numeral; [normaliseChapterTitles] may resolve it.
  final int? _romanCandidate;

  /// The canonical text: ordinals as `kind number` (just the number for a
  /// bare numeral), then the name words. Normalising this text gives the
  /// same text again, and it is equal for titles that differ only in case,
  /// spacing, punctuation, noise words or how a number is written.
  String get text => [
    for (final o in ordinals)
      if (o.kind == OrdinalKind.bare)
        '${o.value}${o.rangeEnd == null ? '' : ' to ${o.rangeEnd}'}'
      else
        '${o.kind.name} ${o.value}${o.rangeEnd == null ? '' : ' to ${o.rangeEnd}'}',
    ...nameTokens,
  ].join(' ');

  /// True when nothing is left (empty or whitespace-only title).
  bool get isEmpty => ordinals.isEmpty && nameTokens.isEmpty;

  /// The name words as one string.
  String get name => nameTokens.join(' ');

  /// The last numeral written (the most specific: "Part 1, Chapter 2" is 2).
  TitleOrdinal? get lastOrdinal => ordinals.isEmpty ? null : ordinals.last;

  /// The number of the last numeral, or null.
  int? get number => lastOrdinal?.value;

  /// The first numeral of [kind], or null.
  TitleOrdinal? ordinalOf(OrdinalKind kind) {
    for (final o in ordinals) {
      if (o.kind == kind) return o;
    }
    return null;
  }

  int? get _romanValue {
    for (final o in ordinals) {
      if (o.form == NumeralForm.roman) return o.value;
    }
    return null;
  }

  @override
  String toString() => 'NormalisedTitle($text)';
}

/// Normalises one chapter [title]. Lone letters that could be Roman numerals
/// ("V", "C", "M") or short words that are valid numerals ("mix") are read as
/// numerals only after a keyword ("Chapter V") or when they are the whole
/// title; use [normaliseChapterTitles] for a list, where the neighbours can
/// decide.
NormalisedTitle normaliseChapterTitle(
  String title, {
  TitleLexicon lexicon = TitleLexicon.english,
}) => _normalise(title, lexicon, resolveRoman: false);

/// Normalises the titles of one chapter list. Like [normaliseChapterTitle],
/// and a lone Roman letter or ambiguous word at the start of a title that
/// has a neighbour written in Roman numerals with a number one apart is read
/// as a numeral too ("IV", "V.", "VI": the "V." is 5), so every title of a
/// list of Roman chapters resolves the same way.
List<NormalisedTitle> normaliseChapterTitles(
  List<String> titles, {
  TitleLexicon lexicon = TitleLexicon.english,
}) {
  final results = [
    for (final t in titles) _normalise(t, lexicon, resolveRoman: false),
  ];
  bool neighbourAgrees(int k, int candidate) {
    for (final n in [k - 1, k + 1]) {
      if (n < 0 || n >= results.length) continue;
      final v = results[n]._romanValue;
      if (v != null && (v - candidate).abs() == 1) return true;
    }
    return false;
  }

  void resolve(int k) {
    final candidate = results[k]._romanCandidate;
    if (candidate != null && neighbourAgrees(k, candidate)) {
      results[k] = _normalise(titles[k], lexicon, resolveRoman: true);
    }
  }

  for (var pass = 0; pass < 2; pass++) {
    for (var k = 0; k < results.length; k++) {
      resolve(k);
    }
    for (var k = results.length - 1; k >= 0; k--) {
      resolve(k);
    }
  }
  return results;
}

/// Roman numeral words that are also ordinary words or abbreviations; read
/// as numerals at the start of a title only in a list context.
const _ambiguousRoman = {
  'mix',
  'mi',
  'li',
  'di',
  'cm',
  'cd',
  'dc',
  'mm',
  'cc',
  'ml',
  'dl',
  'lc',
  'cl', //
};

class _Numeral {
  const _Numeral(this.value, this.form, this.consumed);
  final int value;
  final NumeralForm form;
  final int consumed;
}

NormalisedTitle _normalise(
  String title,
  TitleLexicon lexicon, {
  required bool resolveRoman,
}) {
  final tokens = tokeniseTitle(title, lexicon);
  final ordinals = <TitleOrdinal>[];
  final names = <String>[];
  var candidate = -1;
  const maxOrdinals = CompanionTextLimits.maxMatchTitleOrdinals;

  var i = 0;
  // Leading numeral without a keyword.
  var s = 0;
  while (s < tokens.length && lexicon.noiseWords.contains(tokens[s].text)) {
    s++;
  }
  if (s < tokens.length && !lexicon.kindWords.containsKey(tokens[s].text)) {
    final lead = tokens[s];
    _Numeral? found;
    if (lead.isNumber) {
      found = _Numeral(
        lead.value!,
        lead.suffixed ? NumeralForm.digitsSuffix : NumeralForm.digits,
        1,
      );
    } else {
      final w = _parseWords(tokens, s, lexicon);
      if (w != null) {
        final end = s + w.consumed;
        if (end == tokens.length ||
            tokens[end - 1].sepAfter & TitleSep.numbering != 0) {
          found = w;
        }
      } else {
        final v = _romanValue(lead.text);
        if (v != null) {
          final sole = s + 1 == tokens.length;
          final ambiguous = _ambiguousRoman.contains(lead.text);
          final punctuated = lead.sepAfter & TitleSep.numbering != 0;
          final accept =
              resolveRoman ||
              (sole && !ambiguous) ||
              (punctuated &&
                  !ambiguous &&
                  (lead.text.length > 1 || lead.text == 'i'));
          if (accept) {
            found = _Numeral(v, NumeralForm.roman, 1);
          } else {
            candidate = v;
          }
        }
      }
    }
    if (found != null) {
      ordinals.add(TitleOrdinal(OrdinalKind.bare, found.value, found.form));
      i = s + found.consumed;
    }
  }

  while (i < tokens.length) {
    final tok = tokens[i];
    final kind = lexicon.kindWords[tok.text];
    if (kind != null && ordinals.length < maxOrdinals) {
      var k = i + 1;
      var skipped = 0;
      while (k < tokens.length &&
          skipped < 3 &&
          lexicon.connectorWords.contains(tokens[k].text)) {
        k++;
        skipped++;
      }
      final n = k < tokens.length ? _parseNumeral(tokens, k, lexicon) : null;
      if (n != null) {
        final end = _parseRangeEnd(tokens, k, n, lexicon);
        ordinals.add(TitleOrdinal(kind, n.value, n.form, rangeEnd: end?.value));
        i = k + n.consumed + (end?.consumed ?? 0);
        continue;
      }
    } else if (ordinals.length < maxOrdinals && i + 1 < tokens.length) {
      // "the fourth chapter", "Second Part".
      final w = _parseWords(tokens, i, lexicon);
      if (w != null &&
          w.form == NumeralForm.ordinalWords &&
          i + w.consumed < tokens.length) {
        final next = lexicon.kindWords[tokens[i + w.consumed].text];
        if (next != null) {
          ordinals.add(TitleOrdinal(next, w.value, w.form));
          i += w.consumed + 1;
          continue;
        }
      }
    }
    if (!lexicon.noiseWords.contains(tok.text)) names.add(tok.text);
    i++;
  }
  // A part number after a dash at the end of a named title ("Cinderella—II",
  // "Tom Thumb - IV"): a Roman numeral read as a bare ordinal, so the "i" of
  // "—I" is not a name word shared with "If Ever I See" (task 2.31).
  if (ordinals.isEmpty && names.length >= 2 && tokens.length >= 2) {
    final last = tokens.last;
    final v = _romanValue(last.text);
    if (v != null &&
        !_ambiguousRoman.contains(last.text) &&
        names.last == last.text &&
        tokens[tokens.length - 2].sepAfter & TitleSep.dash != 0) {
      names.removeLast();
      ordinals.add(TitleOrdinal(OrdinalKind.bare, v, NumeralForm.roman));
    }
  }
  return NormalisedTitle._(
    List.unmodifiable(ordinals),
    List.unmodifiable(names),
    candidate < 0 ? null : candidate,
  );
}

/// The end of a range after the numeral [first] that starts at token [k]:
/// "4-5" (a hyphen or dash), "4 to 5", "4 through 5", "4 & 5" ("4 and 5" is not: "Chapter one and two").
/// The end must be written like the start (digits with digits, Roman with
/// Roman, words with words), be larger than the start, and close the range:
/// the title ends there or punctuation follows ("Chapters 4-5: The Storm"),
/// so "Chapter 4 - 5 Ways" and "Part 1 - Chapter 2" are no ranges. Returns
/// the end numeral with the tokens it takes, joiner included.
_Numeral? _parseRangeEnd(
  List<TitleToken> tokens,
  int k,
  _Numeral first,
  TitleLexicon lexicon,
) {
  final last = k + first.consumed - 1;
  var j = last + 1;
  if (j >= tokens.length) return null;
  var joiner = 0;
  final sep = tokens[last].sepAfter;
  if (sep & TitleSep.dash != 0 || sep & TitleSep.ampersand != 0) {
    // The punctuation is the joiner.
  } else if (sep == TitleSep.none &&
      const {'to', 'through', 'thru'}.contains(tokens[j].text)) {
    joiner = 1;
    j++;
  } else {
    return null;
  }
  if (j >= tokens.length) return null;
  final end = _parseNumeral(tokens, j, lexicon);
  if (end == null || end.form != first.form || end.value <= first.value) {
    return null;
  }
  final endLast = j + end.consumed - 1;
  if (endLast + 1 < tokens.length &&
      tokens[endLast].sepAfter == TitleSep.none) {
    return null;
  }
  return _Numeral(end.value, end.form, joiner + end.consumed);
}

/// A numeral after a keyword: digits, number words or Roman numerals.
_Numeral? _parseNumeral(List<TitleToken> tokens, int i, TitleLexicon lexicon) {
  final t = tokens[i];
  if (t.isNumber) {
    return _Numeral(
      t.value!,
      t.suffixed ? NumeralForm.digitsSuffix : NumeralForm.digits,
      1,
    );
  }
  final w = _parseWords(tokens, i, lexicon);
  if (w != null) return w;
  final v = _romanValue(t.text);
  return v == null ? null : _Numeral(v, NumeralForm.roman, 1);
}

const _maxNumberWordTokens = 12;

/// English style number words: "twenty one", "one hundred and five", "the
/// twenty first" (the hyphen is a word boundary already). Values up to
/// 999,999; an ordinal word ends the number.
_Numeral? _parseWords(
  List<TitleToken> tokens,
  int start,
  TitleLexicon lexicon,
) {
  var i = start;
  final first = i;
  var total = 0;
  var current = 0;
  NumberWordRole? last;
  var thousandUsed = false;
  var consumed = 0;
  var ordinal = false;
  while (i < tokens.length && i - first < _maxNumberWordTokens) {
    final text = tokens[i].text;
    var word = lexicon.numberWords[text];
    var step = 1;
    if (word == null &&
        lexicon.andWords.contains(text) &&
        (last == NumberWordRole.hundred || last == NumberWordRole.thousand) &&
        i + 1 < tokens.length) {
      final next = lexicon.numberWords[tokens[i + 1].text];
      if (next != null &&
          (next.role == NumberWordRole.unit ||
              next.role == NumberWordRole.teen ||
              next.role == NumberWordRole.tens)) {
        word = next;
        step = 2;
      }
    }
    if (word == null) break;
    var ok = false;
    switch (word.role) {
      case NumberWordRole.zero:
        ok = last == null;
        if (ok) last = NumberWordRole.zero;
      case NumberWordRole.unit:
        ok =
            last == null ||
            last == NumberWordRole.tens ||
            last == NumberWordRole.hundred ||
            last == NumberWordRole.thousand;
        if (ok) {
          current += word.value;
          last = NumberWordRole.unit;
        }
      case NumberWordRole.teen:
        ok =
            last == null ||
            last == NumberWordRole.hundred ||
            last == NumberWordRole.thousand;
        if (ok) {
          current += word.value;
          last = NumberWordRole.teen;
        }
      case NumberWordRole.tens:
        ok =
            last == null ||
            last == NumberWordRole.hundred ||
            last == NumberWordRole.thousand;
        if (ok) {
          current += word.value;
          last = NumberWordRole.tens;
        }
      case NumberWordRole.hundred:
        ok = last == null || (last == NumberWordRole.unit && current < 10);
        if (ok) {
          current = (current == 0 ? 1 : current) * 100;
          last = NumberWordRole.hundred;
        }
      case NumberWordRole.thousand:
        ok = !thousandUsed && last != NumberWordRole.zero && current < 1000;
        if (ok) {
          total = (current == 0 ? 1 : current) * 1000;
          current = 0;
          thousandUsed = true;
          last = NumberWordRole.thousand;
        }
    }
    if (!ok) break;
    i += step;
    consumed = i - start;
    if (word.ordinal) {
      ordinal = true;
      break;
    }
    if (word.role == NumberWordRole.zero) break;
  }
  if (consumed == 0) return null;
  return _Numeral(
    total + current,
    ordinal ? NumeralForm.ordinalWords : NumeralForm.words,
    consumed,
  );
}

const _romanValues = {
  'i': 1,
  'v': 5,
  'x': 10,
  'l': 50,
  'c': 100,
  'd': 500,
  'm': 1000,
};

/// The value of a strictly valid Roman numeral (1 to 3999, case-insensitive,
/// canonical spelling only), or null.
int? _romanValue(String text) {
  if (text.isEmpty || text.length > 15) return null;
  var total = 0;
  for (var i = 0; i < text.length; i++) {
    final v = _romanValues[text[i]];
    if (v == null) return null;
    final next = i + 1 < text.length ? _romanValues[text[i + 1]] : null;
    if (next != null && next > v) {
      total -= v;
    } else {
      total += v;
    }
  }
  if (total < 1 || total > 3999) return null;
  return _toRoman(total) == text ? total : null;
}

String _toRoman(int n) {
  const symbols = [
    (1000, 'm'), (900, 'cm'), (500, 'd'), (400, 'cd'), (100, 'c'), //
    (90, 'xc'), (50, 'l'), (40, 'xl'), (10, 'x'), (9, 'ix'), (5, 'v'),
    (4, 'iv'), (1, 'i'),
  ];
  final out = StringBuffer();
  var rest = n;
  for (final (value, symbol) in symbols) {
    while (rest >= value) {
      out.write(symbol);
      rest -= value;
    }
  }
  return out.toString();
}
