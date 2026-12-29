@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../support/chapter_matching_fixtures.dart';

NormalisedTitle n(String s) => normaliseChapterTitle(s);

String roman(int n) {
  const symbols = [
    (1000, 'M'), (900, 'CM'), (500, 'D'), (400, 'CD'), (100, 'C'), //
    (90, 'XC'), (50, 'L'), (40, 'XL'), (10, 'X'), (9, 'IX'), (5, 'V'),
    (4, 'IV'), (1, 'I'),
  ];
  final out = StringBuffer();
  var rest = n;
  for (final (v, s) in symbols) {
    while (rest >= v) {
      out.write(s);
      rest -= v;
    }
  }
  return out.toString();
}

void main() {
  group('the four spellings of chapter four', () {
    for (final title in [
      'Chapter IV: The Storm',
      '4. the storm',
      'CHAPTER FOUR — THE STORM',
      'Chapter the Fourth. The Storm',
      'Ｃｈａｐｔｅｒ ４ – The Storm',
      'chapter ٤ the storm',
    ]) {
      test(title, () {
        final t = n(title);
        expect(t.number, 4);
        expect(t.name, 'storm');
        expect(t.ordinals, hasLength(1));
      });
    }
  });

  group('ordinals and kinds', () {
    final cases = <String, List<String>>{
      'Part Two, Chapter One': ['part 2', 'chapter 1'],
      'PART II': ['part 2'],
      'Book III': ['book 3'],
      'Book 3: The Return': ['book 3'],
      'Section 12': ['section 12'],
      'Volume IV': ['volume 4'],
      'Chapter No. 7': ['chapter 7'],
      'Chapter Number 7': ['chapter 7'],
      'Chapter #7': ['chapter 7'],
      'Chapter7': ['chapter 7'],
      'Chapter 4th': ['chapter 4'],
      'the fourth chapter': ['chapter 4'],
      'Second Part': ['part 2'],
      '01 - The Lamp': ['bare 1'],
      '21. The Reckoning': ['bare 21'],
      'XII. The Storm': ['bare 12'],
      'Track 01': ['track 1'],
      'file01.mp3': ['track 1'],
      'Act One': ['episode 1'],
      'Chapter Zero': ['chapter 0'],
    };
    cases.forEach((title, expected) {
      test(title, () {
        expect([
          for (final o in n(title).ordinals) '${o.kind.name} ${o.value}',
        ], expected);
      });
    });
  });

  group('number words', () {
    final cases = <String, int>{
      'one': 1,
      'eleven': 11,
      'nineteen': 19,
      'twenty': 20,
      'twenty-one': 21,
      'twenty one': 21,
      'Ninety-Nine': 99,
      'one hundred': 100,
      'one hundred and five': 105,
      'one hundred five': 105,
      'two hundred and twenty-two': 222,
      'nine hundred ninety nine': 999,
      'one thousand two hundred and one': 1201,
      'the twenty-first': 21,
      'twenty first': 21,
      'hundredth': 100,
      'one hundred and first': 101,
      'thirty-second': 32,
      'twelfth': 12,
    };
    cases.forEach((words, value) {
      test(words, () {
        final t = n('Chapter $words. Name');
        expect(t.number, value, reason: t.toString());
        expect(t.name, 'name');
      });
    });
    test('"and" between chapters does not join numbers', () {
      final t = n('Chapter one and two');
      expect(t.number, 1);
      expect(t.nameTokens, ['and', 'two']);
    });
    test('malformed number words stop at the malformed part', () {
      expect(n('Chapter twenty thirty').nameTokens, ['thirty']);
      expect(n('Chapter one one').nameTokens, ['one']);
    });
  });

  group('Roman numerals', () {
    test('every value 1 to 3999 round trips after a keyword', () {
      for (var v = 1; v <= 3999; v++) {
        expect(n('Chapter ${roman(v)}').number, v, reason: roman(v));
        expect(n('chapter ${roman(v).toLowerCase()}').number, v);
      }
    });
    for (final bad in ['IIII', 'VX', 'IC', 'IIX', 'XM', 'VV', 'MMMM', 'LC']) {
      test('$bad is not a numeral', () {
        final t = n('Chapter $bad');
        expect(t.ordinals, isEmpty);
        expect(t.nameTokens, ['chapter', bad.toLowerCase()]);
      });
    }
    test('words that are valid numerals stay words without context', () {
      for (final w in ['Mix', 'mix', 'Dim', 'Civil', 'Mild', 'Did', 'Lid']) {
        expect(n(w).ordinals, isEmpty, reason: w);
        expect(n('$w Tape').ordinals, isEmpty, reason: w);
      }
      expect(n('I, Robot').ordinals, isEmpty);
      expect(n('I Robot').ordinals, isEmpty);
      expect(n('M. Poirot').ordinals, isEmpty);
      expect(n('Twelve Angry Men').ordinals, isEmpty);
    });
    test('context after a keyword makes any valid numeral a numeral', () {
      expect(n('Chapter Mix').number, 1009);
      expect(n('Part C').number, 100);
      expect(n('Chapter I').number, 1);
    });
    test('a bare title of only the numeral is a numeral', () {
      expect(n('V').number, 5);
      expect(n('x').number, 10);
      expect(n('I').number, 1);
      expect(n('XIV').number, 14);
      expect(n('Twelve').number, 12);
      expect(n('4').number, 4);
    });
    test('lead numeral with a numbering separator', () {
      expect(n('XII. The Storm').number, 12);
      expect(n('iv - the storm').number, 4);
      expect(n('I. A Scandal in Bohemia').number, 1);
      expect(n('Twelve: The Storm').number, 12);
      expect(n('Twelve The Storm').ordinals, isEmpty);
    });
  });

  group('Roman ambiguity across a list', () {
    final chapters = [for (var v = 1; v <= 120; v++) '${roman(v)}. Title'];
    test('lone letters resolve with their neighbours', () {
      final all = normaliseChapterTitles(chapters);
      for (var v = 1; v <= 120; v++) {
        expect(all[v - 1].number, v, reason: chapters[v - 1]);
        expect(all[v - 1].name, 'title');
      }
      // Alone, "V." is a word.
      expect(n('V. Title').ordinals, isEmpty);
    });
    test('ambiguous words resolve between numerals', () {
      final all = normaliseChapterTitles(['MVIII. A', 'MIX. B', 'MX. C']);
      expect([for (final t in all) t.number], [1008, 1009, 1010]);
      expect(
        normaliseChapterTitles(['The Mix', 'Mix', 'Dim']).map((t) => t.number),
        [null, null, null],
      );
    });
    test('the result does not depend on the order of resolution', () {
      final forward = normaliseChapterTitles(chapters);
      final backward = normaliseChapterTitles(chapters.reversed.toList());
      expect(
        [for (final t in forward) t.text],
        [for (final t in backward.reversed) t.text],
      );
    });
    test('non-numeral neighbours do not resolve', () {
      final all = normaliseChapterTitles(['Chapter 4', 'V. The Storm', 'Hi']);
      expect(all[1].ordinals, isEmpty);
    });
  });

  group('folding', () {
    test('unicode variants of dashes, quotes and spaces unify', () {
      final reference = n('Chapter 4 - The Ferryman\'s Daughter').text;
      for (final s in [
        'Chapter\u00a04\u2014The Ferryman\u2019s Daughter',
        'CHAPTER\u20034\u2013 The “Ferrymans” Daughter',
        'Chapter 4 \u2212 The Ferryman`s   Daughter',
        'Chapter\t4:\nThe Ferrymans Daughter',
        'Chapter\u200b 4\u2060 – The Fer\u00adryman’s Daughter',
        '\u202eChapter 4 – The Ferryman’s Daughter\u202c',
        '\ufeffChapter 4. The Ferryman’s Daughter!!',
      ]) {
        expect(n(s).text, reference, reason: s);
      }
    });
    test('diacritics, ligatures and compatibility forms fold', () {
      expect(n('Épilogue').text, n('EPILOGUE').text);
      expect(n('Épilogue').text, 'epilogue');
      expect(n('Cre\u0300me bru\u0302le\u0301e').text, 'creme brulee');
      expect(n('Æsop’s Œuvre').text, 'aesops oeuvre');
      expect(n('ﬁnal ﬂight').text, 'final flight');
      expect(n('Ⅻ. The Storm').number, 12);
      expect(n('Chapter ① ②').number, 1);
      expect(n('Chapter ²').number, 2);
      expect(n('Chapter ١٢').number, 12);
      expect(n('Chapter １２').number, 12);
      expect(n('Chapter ४').number, 4);
    });
    test('no locale surprises', () {
      // Turkish dotted and dotless i.
      expect(n('ISPARTA').text, n('ısparta').text);
      expect(n('İstanbul').text, n('istanbul').text);
      // German sharp s.
      expect(n('STRASSE').text, n('Straße').text);
      expect(n('GROẞ').text, 'gross');
      // Greek final sigma.
      expect(n('ΟΔΥΣΣΕΥΣ').text, n('οδυσσευς').text);
      expect(n('ΟΔΥΣΣΕΥΣ').text, n('οδυσσευσ').text);
    });
    test('empty and blank titles have an empty normal form', () {
      for (final s in ['', ' ', '\t\n', '\u200b', '...', '—', '“”', '🙂']) {
        final t = n(s);
        expect(t.isEmpty, isTrue, reason: s);
        expect(t.text, '');
      }
    });
    test('noise words and keywords', () {
      expect(n('The Storm').text, 'storm');
      expect(n('A Quiet Wedding').text, 'quiet wedding');
      expect(n('Chapter').text, 'chapter');
      expect(n('Part of the Plan').text, 'part of plan');
    });
    test('suffix and extension handling', () {
      expect(n('2nd').number, 2);
      expect(n('21st. Century').number, 21);
      expect(n('Track 03.MP3').text, 'track 3');
    });
  });

  group('lexicon', () {
    test('is extensible', () {
      final german = TitleLexicon.english.merge(
        const TitleLexicon(
          kindWords: {'kapitel': OrdinalKind.chapter},
          optionalKindWords: {},
          noiseWords: {'der', 'die', 'das'},
          connectorWords: {},
          numberWords: {'zwolf': NumberWord(12, NumberWordRole.teen)},
          andWords: {},
          fileExtensions: {},
        ),
      );
      final t = normaliseChapterTitle(
        'Kapitel zwölf: Der Sturm',
        lexicon: german,
      );
      expect(t.ordinalOf(OrdinalKind.chapter)?.value, 12);
      expect(t.name, 'sturm');
    });
  });

  group('numbering style fixtures', () {
    final cases =
        (loadChapterMatchingFixture('numbering-styles')['cases']! as List)
            .cast<Map<String, Object?>>();
    for (final c in cases.where((c) => c['required'] == true)) {
      test('${c['audio']} / ${c['text']}', () {
        final a = n(c['audio']! as String);
        final t = n(c['text']! as String);
        final same =
            a.text == t.text ||
            (a.number != null &&
                a.number == t.number &&
                (a.name.isEmpty || t.name.isEmpty || a.name == t.name));
        expect(same, c['match'], reason: '$a vs $t');
      });
    }
  });

  group('properties', () {
    final samples = <String>[
      'Chapter IV: The Storm',
      '4. the storm',
      'CHAPTER FOUR — THE STORM',
      'Part Two, Chapter One',
      '01 - The Lamp',
      'Mr Pettigrew Resigns',
      'Room 101',
      'the 4 Seasons',
      'Twelve Angry Men',
      'Chapter',
      'Part of the Plan',
      'Book III, Chapter XII. A Long Way Home',
      'Épilogue',
      'chapter chapter 4 4',
      'Act of Union',
      'Chapter the Twenty-First',
      'I. A Scandal',
      'Mix',
      'Chapter 5 — 6 — 7',
      '2nd Chance',
    ];
    for (final s in samples) {
      test('idempotent: $s', () {
        final once = n(s).text;
        expect(n(once).text, once);
      });
      test('insensitive to case, spacing and punctuation: $s', () {
        final base = n(s).text;
        expect(n(s.toUpperCase()).text, base, reason: 'upper');
        expect(n(s.toLowerCase()).text, base, reason: 'lower');
        expect(
          n('  ${s.replaceAll(' ', '   ')}\t').text,
          base,
          reason: 'space',
        );
        expect(n('«$s»').text, base, reason: 'quotes');
        expect(n(s.replaceAll(' ', ' – ')).text, isNotNull);
      });
      test('deterministic: $s', () {
        expect(n(s).text, n(s).text);
        expect(n(s).ordinals, n(s).ordinals);
      });
    }
    test('the 500 chapter fixture titles agree', () {
      for (var v = 1; v <= 500; v++) {
        final a = n('Chapter $v');
        final b = n('CHAPTER ${roman(v)}.');
        expect(a.number, v);
        expect(b.number, v);
        expect(a.text, b.text);
      }
    });
  });

  group('hostile input', () {
    final adversarial = <String, String>{
      'repeated keywords': 'chapter ' * 12500,
      'roman soup': 'MCMXCIVIXLCDMIVXL' * 6000,
      'long digits': '9' * 100000,
      'number words': 'one hundred and ' * 6500,
      'punctuation': '(' * 50000 + '.' * 50000,
      'combining marks': 'e${'\u0301' * 100000}',
      'zero width': '\u200b' * 100000,
      'surrogate halves': '\ud800' * 100000,
      'mixed': 'Chapter ${'IVXLCDM1 ' * 12000}',
      'ordinal suffixes': '1st ' * 25000,
    };
    adversarial.forEach((name, title) {
      test('$name: bounded, fast, no throw', () {
        final watch = Stopwatch()..start();
        final t = n(title);
        watch.stop();
        expect(watch.elapsedMilliseconds, lessThan(budgetOf(2000)));
        expect(
          t.text.length,
          lessThanOrEqualTo(CompanionTextLimits.maxMatchTitleChars * 12),
        );
        expect(
          t.ordinals.length,
          lessThanOrEqualTo(CompanionTextLimits.maxMatchTitleOrdinals),
        );
      });
    });
    test('only the first characters are read', () {
      const limit = CompanionTextLimits.maxMatchTitleChars;
      final head = 'Chapter 4 ${'x' * (limit - 10)}';
      expect(n('$head tail tail').text, n(head).text);
    });
    test('a list of hostile titles does not throw', () {
      final all = normaliseChapterTitles(adversarial.values.toList());
      expect(all, hasLength(adversarial.length));
    });
  }, tags: 'security');

  test('500 by 500 fixture titles normalise within a second', () {
    final audio = [for (var v = 1; v <= 500; v++) 'Chapter $v'];
    final text = [for (var v = 1; v <= 500; v++) 'CHAPTER ${roman(v)}.'];
    final watch = Stopwatch()..start();
    final a = normaliseChapterTitles(audio);
    final t = normaliseChapterTitles(text);
    watch.stop();
    expect(watch.elapsedMilliseconds, lessThan(budgetOf(1000)));
    for (var i = 0; i < 500; i++) {
      expect(a[i].text, t[i].text);
    }
  });

  test('every title of every fixture normalises', () {
    for (final name in chapterMatchingFixtureNames()) {
      final f = loadChapterMatchingFixture(name);
      for (final key in ['audio', 'text']) {
        final list = f[key];
        if (list is! List) continue;
        final titles = [for (final e in list) (e as Map)['title']! as String];
        final all = normaliseChapterTitles(titles);
        for (var i = 0; i < titles.length; i++) {
          expect(all[i].isEmpty, isFalse, reason: '$name ${titles[i]}');
        }
      }
    }
  });
}
