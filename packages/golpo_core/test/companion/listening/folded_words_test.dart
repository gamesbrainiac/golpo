// The words of a text as the search by listening compares them (LOC-201):
// numbered exactly as the word index numbers them, and folded so that
// spelling, accents and punctuation do not matter.
@Timeout(Duration(seconds: 30))
library;

import 'dart:math';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/src/companion/listening/folded_words.dart';
import 'package:test/test.dart';

import '../../support/listening_support.dart';

FoldedWords _fold(String text) => FoldedWords()..add(text);

bool _same(String a, String b) {
  final x = _fold(a);
  final y = _fold(b);
  return x.length == y.length &&
      [for (var i = 0; i < x.length; i++) x.same(i, y, i)].every((e) => e);
}

bool _similar(String a, String b) => _fold(a).similar(0, _fold(b), 0);

void main() {
  group('words are numbered as the index numbers them', () {
    test('in every paragraph of the fixture book', () async {
      final book = await beaconBook();
      for (final chapter in book.chapters) {
        for (final block in chapter.blocks) {
          final text = block.plainText;
          final words = _fold(text);
          expect(words.words, countWords(text), reason: text);
          if (words.length > 0) {
            expect(words.wordOf(words.length - 1), words.words);
          }
        }
      }
    });

    test('in random mixtures of scripts and punctuation', () {
      const pieces = [
        'word', "don't", 'e.g', '3.14', '1,000', '—', '-', ' ', '\n', '’', //
        '漢字', 'ひらがな', 'カタカナ', 'สวัสดีครับ', 'ខ្មែរ', '안녕', 'Привет', 'é',
        'e\u0301', '\u0301', '😀', '.', ',', 'नमस्ते', 'شَمْس', 'x7', '٣',
      ];
      final random = Random(201);
      for (var i = 0; i < 2000; i++) {
        final text = [
          for (var k = random.nextInt(12); k >= 0; k--)
            pieces[random.nextInt(pieces.length)],
        ].join();
        final words = _fold(text);
        expect(words.words, countWords(text), reason: text);
        for (var t = 0; t < words.length; t++) {
          final step = words.wordOf(t) - (t == 0 ? 0 : words.wordOf(t - 1));
          expect(step, anyOf(0, 1), reason: '$text at $t');
        }
      }
    });
  });

  group('what counts as the same word', () {
    const same = {
      'case': ('Wolf', 'wolf'),
      'typographic apostrophe': ('don’t', "don't"),
      'a missing apostrophe': ('dont', "don't"),
      'abbreviation': ('Mr.', 'Mr'),
      'accents': ('naïve café', 'naive cafe'),
      'combining accents': ('cafe\u0301', 'café'),
      'German sharp s': ('Straße', 'Strasse'),
      'Greek final sigma and tonos': ('λόγος', 'ΛΟΓΟΣ'),
      'Russian yo': ('ещё', 'еще'),
      'Vietnamese': ('Việt', 'viet'),
      'Arabic vowel signs': ('شَمْس', 'شمس'),
      'Arabic digits': ('١٩', '19'),
      'thousands separator': ('1,000', '1000'),
    };
    same.forEach((name, pair) {
      test(name, () => expect(_same(pair.$1, pair.$2), isTrue));
    });

    test('almost the same spelling', () {
      expect(_similar('colour', 'color'), isTrue);
      expect(_similar('realise', 'realize'), isTrue);
      expect(_similar('grey', 'gray'), isTrue);
      expect(_similar('Rumpelstiltskin', 'Rumplestilskin'), isTrue);
      expect(_similar('wolf', 'golf'), isTrue);
      expect(_similar('wolf', 'goat'), isFalse);
      expect(_similar('cat', 'hat'), isFalse, reason: 'too short');
      expect(_similar('1865', '1866'), isFalse, reason: 'numbers');
    });

    test('written together or apart', () {
      expect(_fold('today').sameAsPair(0, _fold('to-day'), 0), isTrue);
      expect(_fold('today').sameAsPair(0, _fold('to die'), 0), isFalse);
      expect(_fold('today').sameAsPair(0, _fold('today'), 0), isFalse);
    });
  });
}
