// Joining the names of the chapters, by rules and by the answer of a model
// (add-book-summaries D20).
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/src/summaries/name_list.dart';
import 'package:test/test.dart';

final _order = [for (var i = 0; i < 40; i++) i];

/// A chapter in one or more parts. An entry is "Name; Other | line"; a place
/// begins with "@".
ChapterNames _chapter(int chapter, List<List<String>> parts) => ChapterNames(
  reaches: SummaryPlace(
    audioChapter: chapter,
    textChapter: chapter,
    blockEnd: 1,
  ),
  fingerprint: '$chapter',
  model: 'm',
  parts: [
    for (final part in parts)
      [
        for (final entry in part)
          if (entry.split(' | ') case [final names, ...final line])
            (
              kind: names.startsWith('@')
                  ? SummaryKind.place
                  : SummaryKind.character,
              names: names.replaceFirst('@', '').split('; '),
              line: line.firstOrNull,
            ),
      ],
  ],
);

List<NameEntry> _list(Map<int, List<String>> chapters) =>
    addChapters(const [], [
      for (final MapEntry(:key, :value) in chapters.entries)
        _chapter(key, [value]),
    ], _order);

List<String> _names(List<NameEntry> entries) => [
  for (final e in entries) e.names.join('; '),
];

List<NameEntry>? _answer(String answer, List<NameEntry> entries) =>
    joinByAnswer(answer, entries, entries, _order);

void main() {
  group('by rules', () {
    test('the same first name', () {
      final [e] = _list({
        0: ['Syme | a poet'],
        1: ['Syme; Gabriel | a policeman'],
      });
      expect(e.names, ['Syme', 'Gabriel']);
      expect(e.textChapters, [0, 1]);
      expect(e.line, 'a policeman');
    });

    test('two names in common, or one of two words', () {
      expect(
        _names(
          _list({
            0: ['Gabriel Syme; Syme; the poet'],
            1: ['the poet; Syme'],
            2: ['the Detective; Gabriel Syme'],
          }),
        ),
        ['Gabriel Syme; Syme; the poet; the Detective'],
      );
    });

    test('one short name in common is not enough', () {
      expect(
        _list({
          0: ['Anna Vale; Vale'],
          1: ['Peter Vale; Vale'],
        }),
        hasLength(2),
      );
    });

    test('never two of one answer', () {
      expect(
        _list({
          0: ['Gregory; Lucian', 'Lucian; Gregory'],
        }),
        hasLength(2),
      );
    });

    test('never a person and a place', () {
      expect(
        _list({
          0: ['Marsh'],
          1: ['@Marsh'],
        }),
        hasLength(2),
      );
    });

    test('a short name goes into the full one', () {
      expect(
        _names(
          _list({
            0: ['Gregory'],
            1: ['Lucian Gregory; Gregory'],
          }),
        ),
        ['Lucian Gregory; Gregory'],
      );
    });

    test('but not when a sister has the name too', () {
      expect(
        _list({
          0: ['Gregory'],
          1: ['Lucian Gregory; Gregory', 'Rosamond Gregory'],
        }),
        hasLength(3),
      );
    });

    test('a part of a long chapter is read like a chapter', () {
      final entries = addChapters(const [], [
        _chapter(0, [
          ['Mina | writes'],
          ['Mina | waits', 'Lucy'],
        ]),
      ], _order);
      expect(_names(entries), ['Mina', 'Lucy']);
      expect(entries.first.textChapters, [0]);
      expect(entries.first.line, 'waits');
    });

    test(
      'a chapter heard further replaces what it said, and keeps the rest',
      () {
        final first = _list({
          0: ['Jonathan Harker | a solicitor'],
          1: ['Jonathan Harker | a guest', 'Mina | a friend'],
        });
        final now = addChapters(first, [
          _chapter(1, [
            ['Jonathan Harker | a prisoner'],
          ]),
        ], _order);
        expect(_names(now), ['Jonathan Harker']);
        expect(now.single.lines, {0: 'a solicitor', 1: 'a prisoner'});
      },
    );
  });

  group('what the model is asked', () {
    test('the first line and the two latest', () {
      final entries = _list({
        0: ['Lucian Gregory; Gregory | a poet', '@Saffron Park | a suburb.'],
        1: ['Gregory | a host'],
        2: ['Gregory | a rival', 'Syme'],
        3: ['Gregory | an enemy'],
      });
      expect(
        listFor(entries, _order),
        '1 | PERSON | Lucian Gregory; Gregory | Chapter 1: a poet. '
        'Chapter 3: a rival. Chapter 4: an enemy.\n'
        '2 | PLACE | Saffron Park | Chapter 1: a suburb.\n'
        '3 | PERSON | Syme',
      );
    });

    test(
      'places are left out first, then whoever was there once, long ago',
      () {
        final entries = _list({
          0: ['Syme', 'Gregory', '@Park'],
          1: ['Syme', 'Bull', '@Leicester Square'],
          2: ['Syme', '@Park'],
        });
        final gone = <String>[];
        var before = entries;
        for (var n = entries.length - 1; n > 0; n--) {
          final less = withoutLeast(
            entries,
            _order,
            fits: (count, _) => count <= n,
          );
          gone.add(before.firstWhere((e) => !less.contains(e)).names.first);
          before = less;
        }
        expect(gone, ['Leicester Square', 'Park', 'Gregory', 'Bull']);
      },
    );
  });

  group('the answer', () {
    final entries = _list({
      0: ['Jonathan | a solicitor', '@Bistritz | a town'],
      1: ['Mr. Harker | called Jonathan by his hosts'],
      2: ['Mina | his friend'],
    });

    test('joins, and gives each its line', () {
      final after = _answer(
        'Here is the list:\n1, 3 | a solicitor on a journey\n'
        '**2** | a town on the way\n4 | his friend at home',
        entries,
      )!;
      expect(_names(after), ['Mr. Harker; Jonathan', 'Bistritz', 'Mina']);
      expect(
        [for (final e in after) e.line],
        ['a solicitor on a journey', 'a town on the way', 'his friend at home'],
      );
      expect(after.first.textChapters, [0, 1]);
    });

    test('names repeated in front are cut off', () {
      for (final line in [
        'PERSON | Jonathan | a solicitor abroad',
        'Jonathan; Mr. Harker | a solicitor abroad',
        'Jonathan: a solicitor abroad',
        '**Jonathan**, a solicitor abroad',
        'Mr. Harker; Jonathan – a solicitor abroad',
      ]) {
        final after = _answer('1, 3 | $line', entries)!;
        expect(after.first.line, 'a solicitor abroad', reason: line);
      }
      final after = _answer('4 | Mina is a friend', entries)!;
      expect(after.last.line, 'Mina is a friend');
    });

    test('what is not named keeps its own line', () {
      final after = _answer('4 | a friend', entries)!;
      expect(after, hasLength(4));
      expect(after.first.line, 'a solicitor');
    });

    test('refused: an unknown number, one used before, a person with a '
        'place', () {
      for (final answer in [
        '1, 9 | x',
        '0 | x',
        '1, 99999999999999999999999 | x',
        '1, 2 | x',
      ]) {
        final after = _answer(answer, entries)!;
        expect(_names(after), _names(entries), reason: answer);
        expect(after.first.line, 'a solicitor', reason: answer);
      }
      final after = _answer('1 | one\n1, 3 | two', entries)!;
      expect(after, hasLength(4));
      expect(after.first.line, 'one');
    });

    test('an answer that cannot be read', () {
      for (final answer in [
        '',
        'I need the list.',
        'Jonathan | a man',
        '1. x',
      ]) {
        expect(_answer(answer, entries), isNull, reason: answer);
      }
    });

    test('Syme and Gregory, who were in one chapter, stay two', () {
      final list = _list({
        0: ['Syme | a poet who argues with Gregory', 'Gregory | a poet'],
        1: ['Syme | a policeman'],
      });
      expect(_answer('1, 2 | a poet and policeman', list), hasLength(2));
    });

    test('Harker and Dracula stay two: one chapter, or nothing in common', () {
      for (final chapters in [
        {
          0: ['Jonathan Harker | a guest', 'Count Dracula | his host'],
        },
        {
          0: ['Jonathan Harker | a guest'],
          1: ['Count Dracula | a host'],
        },
      ]) {
        final list = _list(chapters);
        expect(_answer('1, 2 | a man in a castle', list), hasLength(2));
      }
    });

    test('one chapter, but a name in common: one', () {
      final list = _list({
        0: ['Anna Vale; Vale', 'Miss Vale; Vale'],
      });
      expect(_answer('1, 2 | a nurse', list), hasLength(1));
    });

    test(
      'a third one who has nothing to do with the others costs the join',
      () {
        final list = _list({
          0: ['Jonathan | a solicitor'],
          1: ['Mr. Harker | also called Jonathan'],
          2: ['Quincey Morris | a Texan'],
        });
        expect(_answer('1, 2, 3 | men', list), hasLength(3));
      },
    );

    test('a line that was joined goes when a later chapter knows more', () {
      final joined = _answer('1, 3 | a solicitor abroad', entries)!;
      expect(
        addChapters(joined, const [], _order).first.line,
        'a solicitor abroad',
      );
      final more = addChapters(joined, [
        _chapter(5, [
          ['Jonathan; Mr. Harker | a prisoner'],
        ]),
      ], _order);
      expect(_names(more), contains('Mr. Harker; Jonathan'));
      expect(more.first.line, 'a prisoner');
    });
  });

  test('a thousand people are joined in no time', () {
    final chapters = [
      for (var c = 0; c < 40; c++)
        _chapter(c, [
          [
            for (var i = 0; i < 25; i++)
              'Anna$c-$i Vale$c-$i; Anna$c-$i | a nurse',
            'Vale$c-1',
          ],
        ]),
    ];
    final watch = Stopwatch()..start();
    final all = addChapters(const [], chapters, _order);
    withoutLeast(all, _order, fits: (count, cost) => cost < 2000);
    expect(watch.elapsedMilliseconds, lessThan(1000));
    expect(all.length, greaterThanOrEqualTo(1000));
  });
}
