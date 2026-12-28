// The sentence and the paragraph of a word (locate-by-listening task 6.10).
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

ParagraphBlock _p(String text) => ParagraphBlock([TextRun(text)]);

String _cut(TextBlock block, TextPart part) =>
    block.plainText.substring(part.start, part.end);

/// The sentence that holds the first [word] of [text].
String _sentence(String text, String word) {
  final at = text.indexOf(word);
  expect(at, isNonNegative, reason: word);
  final block = _p(text);
  final place = placeOfWord(block, countWords(text.substring(0, at)) + 1)!;
  expect(_cut(block, place.word), startsWith(word));
  expect(_cut(block, place.paragraph), text);
  return _cut(block, place.sentence);
}

void main() {
  group('the sentence of a word', () {
    for (final (name, text, word, want) in [
      ('first', 'One here. Two there. Three.', 'here', 'One here.'),
      ('middle', 'One here. Two there. Three.', 'Two', 'Two there.'),
      ('last', 'One here. Two there. Three.', 'Three', 'Three.'),
      (
        'no punctuation',
        'nothing ends in here',
        'ends',
        'nothing ends in here',
      ),
      ('quoted', 'He left. “Come back!” She ran.', 'back', '“Come back!”'),
      (
        'a quotation that goes on',
        '“Where are you?” he asked. She hid.',
        'Where',
        '“Where are you?” he asked.',
      ),
      ('straight quotes', 'So. "Run!" "Why?" No.', 'Why', '"Why?"'),
      (
        'titles and initials',
        'Yes. Mr. J. R. Smith met Dr. Jones. He bowed.',
        'met',
        'Mr. J. R. Smith met Dr. Jones.',
      ),
      (
        'short forms',
        'Yes. The U.S. Navy, e.g. London, saw No. 7. No. He sank.',
        'Navy',
        'The U.S. Navy, e.g. London, saw No. 7.',
      ),
      ('the word I', 'It was I. He fled.', 'fled', 'He fled.'),
      ('numbers', 'It is 3.14 or 1,000. Good.', 'or', 'It is 3.14 or 1,000.'),
      (
        'spaced full stops',
        'Well . . . perhaps so. Now.',
        'perhaps',
        'Well . . . perhaps so.',
      ),
      ('dots', 'Hm... yes, he said. Now.', 'yes', 'Hm... yes, he said.'),
      (
        'a line break',
        'O rose,\nthou art sick! Bye.',
        'art',
        'O rose,\nthou art sick!',
      ),
      ('French', '« Oui. » Il partit. « Non ! »', 'Oui', '« Oui. »'),
      ('Spanish', 'Sí. ¿Dónde está? Aquí.', 'está', '¿Dónde está?'),
      ('German', 'Ja. „Komm!“ Er kam.', 'Komm', '„Komm!“'),
      ('Chinese', '他走了。“你好！”她说。', '你', '“你好！”'),
      ('Hindi', 'वह गया। वह आया।', 'आया', 'वह आया।'),
      (
        'beyond the first plane',
        '😀 Yes 😀! Then 😀 this. No.',
        'this',
        'Then 😀 this.',
      ),
    ]) {
      test(name, () => expect(_sentence(text, word), want));
    }

    test('a very long one: the part around the word, from pause to pause', () {
      final parts = [for (var i = 0; i < 60; i++) 'Part $i has some words'];
      final text = 'Short. ${parts.join(', ')}. After.';
      for (final i in [0, 3, 20, 57, 59]) {
        final at = countWords(text.substring(0, text.indexOf('Part $i has')));
        final block = _p(text);
        final place = placeOfWord(block, at + 2)!;
        final cut = _cut(block, place.sentence);
        expect(cut, contains('Part $i'));
        expect(cut, startsWith('Part '));
        expect(cut, matches(RegExp(r'words[,.]$')));
        expect(cut.length, lessThanOrEqualTo(kMaxSentenceChars));
        expect(cut, isNot(contains('Short')));
        expect(cut, isNot(contains('After')));
      }
    });

    test('without any punctuation: whole words', () {
      final text = [for (var i = 0; i < 400; i++) 'word$i'].join(' ');
      for (final i in [0, 1, 200, 398, 399]) {
        final block = _p(text);
        final place = placeOfWord(block, i + 1)!;
        final cut = _cut(block, place.sentence);
        expect(cut.split(' '), contains('word$i'));
        expect(text.split(' '), containsAll(cut.split(' ')));
        expect(cut.length, inInclusiveRange(100, kMaxSentenceChars));
      }
    });

    test('one endless word', () {
      final block = _p('a${'b' * 1000}');
      expect(placeOfWord(block, 1)!.sentence, (start: 0, end: 1001));
    });
  });

  test('every word of every kind of block is in its own sentence and '
      'paragraph, counted as the index counts', () {
    final blocks = [
      const HeadingBlock(1, [TextRun('The House. Part Two')]),
      BlockQuoteBlock([_p('First one. Second one.'), _p('Third one.')]),
      ListBlock(
        ordered: false,
        start: 1,
        items: [
          TextListItem([_p('milk and tea')]),
          TextListItem([
            _p('bread'),
            BlockQuoteBlock([_p('fresh. Not old.')]),
          ]),
        ],
      ),
      const PreformattedBlock('a  b\nc. D e'),
      const TableBlock([
        [
          TextTableCell([TextRun('one two')]),
          TextTableCell([TextRun('three')]),
        ],
        [
          TextTableCell([TextRun('four')]),
        ],
      ]),
    ];
    for (final block in blocks) {
      final paragraphs = [
        for (final p in paragraphsOf(block)) (p.start, p.start + p.text.length),
      ];
      for (final p in paragraphsOf(block)) {
        expect(
          block.plainText.substring(p.start, p.start + p.text.length),
          p.text,
        );
      }
      final words = countWords(block.plainText);
      var last = -1;
      for (var n = 1; n <= words; n++) {
        final (:word, :sentence, :paragraph) = placeOfWord(block, n)!;
        expect(word.start, greaterThan(last));
        last = word.start;
        expect(sentence.start, lessThanOrEqualTo(word.start));
        expect(sentence.end, greaterThanOrEqualTo(word.end));
        expect(paragraph.start, lessThanOrEqualTo(sentence.start));
        expect(paragraph.end, greaterThanOrEqualTo(sentence.end));
        expect(paragraphs, contains((paragraph.start, paragraph.end)));
      }
      expect(placeOfWord(block, words + 1), isNull);
      expect(placeOfWord(block, 0), isNull);
    }
    expect(placeOfWord(const HorizontalRuleBlock(), 1), isNull);
  });
}
