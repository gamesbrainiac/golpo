import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  // (a, b, sign of compareNatural(a, b))
  final cases = <(String, String, int)>[
    ('1', '2', -1),
    ('2', '10', -1),
    ('10', '2', 1),
    ('1', '10', -1),
    ('9', '10', -1),
    ('99', '100', -1),
    ('2.mp3', '10.mp3', -1),
    ('Part 2', 'Part 10', -1),
    ('Part 2.mp3', 'Part 10.mp3', -1),
    ('Part 1.mp3', 'Part 2.mp3', -1),
    ('01', '2', -1),
    ('002', '10', -1),
    ('01', '1', 1),
    ('1', '01', -1),
    ('001', '01', 1),
    ('1', '1', 0),
    ('a2b10', 'a2b9', 1),
    ('a2b9', 'a2b10', -1),
    ('a10', 'a9', 1),
    ('a', 'A', 1),
    ('apple', 'Banana', -1),
    ('Banana', 'apple', 1),
    ('chapter', 'Chapter', 1),
    ('Chapter 2', 'chapter 10', -1),
    ('CHAPTER 2', 'chapter 2', -1),
    ('a', 'a1', -1),
    ('a1', 'a', 1),
    ('1a', 'a', -1),
    ('a', '1a', 1),
    ('', 'a', -1),
    ('a', '', 1),
    ('', '', 0),
    ('track', 'track 1', -1),
    ('Straße 2', 'Straße 10', -1),
    ('Émile 2', 'Émile 10', -1),
    ('é', 'f', 1),
    ('Ωmega 3', 'ωmega 12', -1),
    ('第2章', '第10章', -1),
    ('Глава 2', 'Глава 10', -1),
    ('Глава 2', 'глава 2', -1),
    (
      '99999999999999999999999999999999',
      '100000000000000000000000000000000',
      -1,
    ),
    (
      '100000000000000000000000000000001',
      '100000000000000000000000000000002',
      -1,
    ),
    ('0000000000000000000000000000000009', '10', -1),
    ('9223372036854775808', '9223372036854775807', 1),
    ('18446744073709551616', '18446744073709551615', 1),
    ('1.5', '1.10', -1),
    ('Part 1 - Intro', 'Part 1 - Outro', -1),
    ('Part 1', 'Part 1 b', -1),
    ('x_2', 'x_10', -1),
    ('CD1', 'CD2', -1),
    ('Disc 9', 'Disc 10', -1),
  ];

  group('compareNatural', () {
    for (final (a, b, expected) in cases) {
      test('"$a" vs "$b" is $expected', () {
        expect(compareNatural(a, b).sign, expected);
        expect(compareNatural(b, a).sign, -expected, reason: 'antisymmetric');
      });
    }

    test('there are at least 30 cases', () {
      expect(cases.length, greaterThanOrEqualTo(30));
    });

    test('a number longer than any integer type does not overflow', () {
      final big = '9' * 5000;
      final bigger = '1${'0' * 5000}';
      expect(compareNatural(big, bigger), -1);
      expect(compareNatural('a$big', 'a$bigger'), -1);
      expect(compareNatural(bigger, big), 1);
    });

    test('is a total order on distinct strings', () {
      final names = ['a', 'A', '1', '01', '001', 'a1', 'A1', 'a01', 'B', 'b'];
      for (final a in names) {
        for (final b in names) {
          if (a != b) {
            expect(compareNatural(a, b), isNot(0), reason: '"$a" vs "$b"');
          }
        }
      }
    });

    test('is transitive on a shuffled set', () {
      final names = [
        for (var i = 0; i < 25; i++) ...['Part $i', 'part 0$i', 'Part ${i}b'],
      ];
      final sorted = naturalSorted(names);
      final reversed = naturalSorted(names.reversed);
      expect(reversed, sorted);
      for (var i = 0; i + 1 < sorted.length; i++) {
        expect(compareNatural(sorted[i], sorted[i + 1]), lessThan(0));
      }
    });
  });

  group('naturalSorted', () {
    test('counts like a person', () {
      expect(naturalSorted(['10', '9', '2', '1', '11', '100']), [
        '1',
        '2',
        '9',
        '10',
        '11',
        '100',
      ]);
    });

    test('Part 2, Part 10, Part 1', () {
      expect(naturalSorted(['Part 2.mp3', 'Part 10.mp3', 'Part 1.mp3']), [
        'Part 1.mp3',
        'Part 2.mp3',
        'Part 10.mp3',
      ]);
    });

    test('leading zeros keep their numeric place', () {
      expect(naturalSorted(['10', '02', '1', '01', '2']), [
        '1',
        '01',
        '2',
        '02',
        '10',
      ]);
    });

    test('does not change the input', () {
      final input = ['b', 'a'];
      naturalSorted(input);
      expect(input, ['b', 'a']);
    });
  });

  group('compareFileNamesNaturally', () {
    test('the extension dot does not decide the order', () {
      // Whole names: "chapter 1 - intro.mp3" < "chapter 1.mp3" (space < dot).
      expect(
        compareFileNamesNaturally('Chapter 1.mp3', 'Chapter 1 - Intro.mp3'),
        lessThan(0),
      );
    });

    test('same stem, different extension is decided by the extension', () {
      expect(compareFileNamesNaturally('01.m4a', '01.mp3'), lessThan(0));
    });

    test('numbered files', () {
      final files = ['10.mp3', '2.mp3', '1.mp3', '02.mp3']
        ..sort(compareFileNamesNaturally);
      expect(files, ['1.mp3', '2.mp3', '02.mp3', '10.mp3']);
    });
  });
}
