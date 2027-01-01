// Reading the names in an answer, and the check against the text that was sent
// (add-book-summaries D20).
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/src/summaries/name_answers.dart';
import 'package:golpo_core/src/summaries/name_query.dart';
import 'package:test/test.dart';

const _text = [
  'The Driver of the Coach',
  'I was waiting for Jonathan when the driver came. “The Colonel is here,” he '
      'said, and the Colonel laughed.',
  'Mr. Harker went to Bistritz. Mina wrote to him. Will you come, will you?',
  'The room was cold. In the room stood Dr. Van Helsing.',
];

Future<List<List<Object?>>?> _read(
  String answer, [
  List<String> text = _text,
]) async => (await readNames(
  answer,
  text,
))?.map((n) => [n.kind.name, n.names, n.line]).toList();

Future<String?> _written(String name, List<String> text) async =>
    (await NameChecker.of(text)).nameOf(name);

Future<bool> _isName(String name, List<String> text) async =>
    await _written(name, text) != null;

void main() {
  group('reading', () {
    test('a person and a place', () async {
      expect(
        await _read(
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
        'around it', () async {
      expect(
        await _read(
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

    test('a missing third part is no error', () async {
      expect(
        await _read('PERSON | Jonathan\nPERSON | Mina |\nPLACE | Bistritz | -'),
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

    test('quotation marks inside a line stay', () async {
      expect(await _read('PERSON | Mina | the one they call "the Fair"'), [
        [
          'character',
          ['Mina'],
          'the one they call "the Fair"',
        ],
      ]);
    });

    test('a list without names', () async {
      for (final answer in [
        '-',
        ' – \n',
        '"-"',
        'PERSON | - | -',
        'PERSON | I | the narrator\nPLACE | NONE | none',
      ]) {
        expect(await _read(answer), isEmpty, reason: answer);
      }
    });

    test('what cannot be read', () async {
      for (final answer in [
        'Please give me the text of the chapter.',
        '{"people": ["Jonathan"]}',
        'Jonathan | a solicitor',
        'The people are Jonathan and Mina - both are young.',
      ]) {
        expect(await _read(answer), isNull, reason: answer);
      }
    });

    test('a model that repeats itself gives one entry', () async {
      expect(
        await _read(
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
    test('an invented name goes, and its entry with it', () async {
      expect(
        await _read(
          'PERSON | Lucy Westenra | a friend\nPERSON | Mina; Lucy | she',
        ),
        [
          [
            'character',
            ['Mina'],
            'she',
          ],
        ],
      );
    });

    test('Mina Harker, before the book marries her', () async {
      expect(await _read('PERSON | Mina Harker; Mina | writes a letter'), [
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
      test('"$name" ${stays ? 'stays' : 'goes'}', () async {
        expect(await _isName(name, _text), stays);
      });
    }

    test('without the heading the driver is no name', () async {
      expect(await _isName('the driver', _text.skip(1).toList()), isFalse);
    });

    test('a full stop inside a name begins no sentence', () async {
      expect(await _isName('Dr. Bull', ['Dr. Bull came.']), isTrue);
    });

    test('a name is not put together from two paragraphs', () async {
      expect(
        await _isName('Anna Vale', ['I saw Anna', 'Vale was there']),
        isFalse,
      );
    });

    test('scripts without capitals', () async {
      for (final (name, text) in [
        ('미나', '미나는 편지를 썼다.'),
        ('森', '森は静かだった。'),
        ('نينا', 'كتبت نينا رسالة.'),
        ('ნინო', 'წერილი ნინო დაწერა.'),
      ]) {
        expect(await _isName(name, [text]), isTrue, reason: name);
      }
      expect(await _isName('ع', ['ع و']), isFalse);
    });
  });

  group('a name is stored as the book writes it', () {
    for (final (name, written) in [
      ('JONATHAN', 'Jonathan'),
      ('the colonel', 'the Colonel'),
      ('The Colonel', 'the Colonel'),
      ('mr harker', 'Mr. Harker'),
      ('van  helsing', 'Van Helsing'),
      ('M\u0131na', 'Mina'),
    ]) {
      test('"$name"', () async => expect(await _written(name, _text), written));
    }

    test('not as in a heading in capitals, unless that is all', () async {
      const heading = 'CHAPTER TWO. MR. HARKER';
      expect(await _written('Mr. Harker', [heading]), 'MR. HARKER');
      expect(
        await _written('mr. harker', [heading, 'Mr. Harker came.']),
        'Mr. Harker',
      );
    });

    test('in one line and without hidden characters', () async {
      expect(
        await _written('Dr Bull', ['Then Dr.\n\u202EBu\u00ADll\u202C came.']),
        anyOf('Dr. Bull', isNull),
      );
      expect(
        await _written('Dr Bull', ['Then Dr.\nBu\u00ADll came.']),
        'Dr. Bull',
      );
    });

    test('with the joiners that Persian and Indian names need', () async {
      for (final (name, text) in [
        ('علی\u200Cرضا', 'سپس علی\u200Cرضا آمد.'),
        ('র\u200D্যাচেল', 'তারপর র\u200D্যাচেল এল।'),
      ]) {
        // Also when the model leaves the joiner out.
        for (final said in [
          name,
          name.replaceAll(RegExp('[\u200C\u200D]'), ''),
        ]) {
          expect(await _written(said, [text]), name);
        }
        expect(NameQuery(name).occursIn(text), isTrue);
      }
    });

    test('nothing of what the model added is left', () async {
      expect(
        await _read('PERSON | \u202Emina\u0007 | she'),
        anyOf(isEmpty, [
          [
            'character',
            ['Mina'],
            'she',
          ],
        ]),
      );
    });
  });

  group('a line', () {
    test('has no control, format or direction characters', () {
      expect(
        trimLine(
          'a\u0000 \u202Efriend\u202C\u2066 of\u2028Mina\u200B\u001B[1m',
        ),
        'a friend of Mina [1m',
      );
      expect(trimLine('\u202E\u0007'), isNull);
      // Persian and the scripts of India need these two.
      expect(trimLine('می\u200Cرود'), 'می\u200Cرود');
    });

    test('is not longer than 200 characters, cut at a word', () {
      final line = trimLine('word ' * 1000)!;
      expect(line.length, lessThanOrEqualTo(200));
      expect(line, endsWith('word…'));
      final solid = trimLine('\u{20000}' * 1000)!;
      expect(solid.length, lessThanOrEqualTo(200));
      expect(solid.runes.where((r) => r >= 0xD800 && r <= 0xDFFF), isEmpty);
    });
  });

  group('an answer that lost its way is read in no time:', () {
    final chapter = [
      for (var i = 0; i < 400; i++)
        'Then Mina and Jonathan went on to $i. ' * 4,
    ];
    for (final (what, answer) in [
      ('spaces', 'PERSON | Mina${' ' * 20000}x | a${' ' * 20000}b'),
      ('quotes', 'PERSON | ${'"' * 20000}Mina${'* ' * 20000}x | she'),
      (
        'lines',
        [for (var i = 0; i < 20000; i++) 'PERSON | Name$i | he'].join('\n'),
      ),
      (
        'names',
        'PERSON | ${[for (var i = 0; i < 20000; i++) 'Name$i'].join('; ')} | he',
      ),
    ]) {
      test(what, () async {
        final watch = Stopwatch()..start();
        await readNames(answer, chapter);
        expect(watch.elapsedMilliseconds, lessThan(1000));
      });
    }
  });
}
