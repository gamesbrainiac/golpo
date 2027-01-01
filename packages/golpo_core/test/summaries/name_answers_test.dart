// Reading the names in an answer, and the check against the text that was sent
// (add-book-summaries D20).
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/src/summaries/name_answers.dart';
import 'package:test/test.dart';

const _text = [
  'The Driver of the Coach',
  'I was waiting for Jonathan when the driver came. “The Colonel is here,” he '
      'said, and the Colonel laughed.',
  'Mr. Harker went to Bistritz. Mina wrote to him. Will you come, will you?',
  'The room was cold. In the room stood Dr. Van Helsing.',
];

List<List<Object?>>? _read(String answer, [List<String> text = _text]) =>
    readNames(
      answer,
      text,
    )?.map((n) => [n.kind.name, n.names, n.line]).toList();

void main() {
  group('reading', () {
    test('a person and a place', () {
      expect(
        _read(
          'PERSON | Jonathan; Mr. Harker | a solicitor\n'
          'PLACE | Bistritz | a town',
        ),
        [
          [
            'character',
            ['Jonathan', 'Mr. Harker'],
            'a solicitor',
          ],
          [
            'place',
            ['Bistritz'],
            'a town',
          ],
        ],
      );
    });

    test('with decoration, in small letters, with a colon and with talk '
        'around it', () {
      expect(
        _read(
          'Here are the names, each with a line:\r\n\r\n'
          '1. **PERSON** | **"Jonathan"** | *a solicitor*\r\n'
          '- person: Mina | his friend\r\n'
          '| PLACE | `Bistritz` | “a town” |\r\n'
          'The place is cold | dark\r\n'
          'PERSONS | Mr. Harker | nobody',
        ),
        [
          [
            'character',
            ['Jonathan'],
            'a solicitor',
          ],
          [
            'character',
            ['Mina'],
            'his friend',
          ],
          [
            'place',
            ['Bistritz'],
            'a town',
          ],
        ],
      );
    });

    test('a missing third part is no error', () {
      expect(
        _read('PERSON | Jonathan\nPERSON | Mina |\nPLACE | Bistritz | -'),
        [
          [
            'character',
            ['Jonathan'],
            null,
          ],
          [
            'character',
            ['Mina'],
            null,
          ],
          [
            'place',
            ['Bistritz'],
            null,
          ],
        ],
      );
    });

    test('quotation marks inside a line stay', () {
      expect(_read('PERSON | Mina | the one they call "the Fair"'), [
        [
          'character',
          ['Mina'],
          'the one they call "the Fair"',
        ],
      ]);
    });

    test('a list without names', () {
      for (final answer in [
        '-',
        ' – \n',
        '"-"',
        'PERSON | - | -',
        'PERSON | I | the narrator\nPLACE | NONE | none',
      ]) {
        expect(_read(answer), isEmpty, reason: answer);
      }
    });

    test('what cannot be read', () {
      for (final answer in [
        'Please give me the text of the chapter.',
        '{"people": ["Jonathan"]}',
        'Jonathan | a solicitor',
        'The people are Jonathan and Mina - both are young.',
      ]) {
        expect(_read(answer), isNull, reason: answer);
      }
    });

    test('a model that repeats itself gives one entry', () {
      expect(
        _read(
          'PERSON | Mina | a friend\nPERSON | mina; Jonathan | a wife\n'
          'PLACE | Mina | a mine',
        ),
        [
          [
            'character',
            ['Mina', 'Jonathan'],
            'a friend',
          ],
          [
            'place',
            ['Mina'],
            'a mine',
          ],
        ],
      );
    });
  });

  group('the check', () {
    test('an invented name goes, and its entry with it', () {
      expect(
        _read('PERSON | Lucy Westenra | a friend\nPERSON | Mina; Lucy | she'),
        [
          [
            'character',
            ['Mina'],
            'she',
          ],
        ],
      );
    });

    test('Mina Harker, before the book marries her', () {
      expect(_read('PERSON | Mina Harker; Mina | writes a letter'), [
        [
          'character',
          ['Mina'],
          'writes a letter',
        ],
      ]);
    });

    for (final (name, stays) in [
      ('Jonathan', true),
      ('Jonath', false),
      ('the Colonel', true),
      ('Van Helsing', true),
      // Only after a full stop, and never small.
      ('Mina', true),
      ('Harker', true),
      // Only after a full stop, and small too.
      ('Will', false),
      ('the room', false),
      ('The room', false),
      ('the driver', true), // the heading writes it "The Driver"
      ('I', false),
      ('', false),
      ('?', false),
    ]) {
      test('"$name" ${stays ? 'stays' : 'goes'}', () {
        expect(isNameIn(name, _text), stays);
      });
    }

    test('without the heading the driver is no name', () {
      expect(isNameIn('the driver', _text.skip(1).toList()), isFalse);
    });

    test('a full stop inside a name begins no sentence', () {
      expect(isNameIn('Dr. Bull', ['Dr. Bull came.']), isTrue);
    });

    test('a name is not put together from two paragraphs', () {
      expect(isNameIn('Anna Vale', ['I saw Anna', 'Vale was there']), isFalse);
    });

    test('scripts without capitals', () {
      for (final (name, text) in [
        ('미나', '미나는 편지를 썼다.'),
        ('森', '森は静かだった。'),
        ('نينا', 'كتبت نينا رسالة.'),
        ('ნინო', 'წერილი ნინო დაწერა.'),
      ]) {
        expect(isNameIn(name, [text]), isTrue, reason: name);
      }
      expect(isNameIn('ع', ['ع و']), isFalse);
    });
  });
}
