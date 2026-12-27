// How a correction moves the later chapters (add-companion-texts task 3.28):
// half chapters, interludes, several shifts, real names, front and back
// matter, "No match", the ends of the lists, and rules that hold for any
// input.
@Timeout(Duration(seconds: 30))
library;

import 'dart:math';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

List<String> _n(int from, int to) => [
  for (var i = from; i <= to; i++) 'Chapter $i',
];

/// Text title per audio chapter ('-' for none) with [fixed], which names
/// chapters by title (a null value is "No match").
List<String> _match(
  List<String> audio,
  List<String> text, [
  Map<String, String?> fixed = const {},
]) {
  final r = alignChapters(
    audio,
    text,
    fixed: {
      for (final e in fixed.entries)
        audio.indexOf(e.key): e.value == null ? null : text.indexOf(e.value!),
    },
  );
  return [
    for (var i = 0; i < audio.length; i++)
      if (r.textFor(i) case final t?) text[t] else '-',
  ];
}

void main() {
  final half = [..._n(1, 5), 'Chapter 5.5', ..._n(6, 8)];

  group('a shift', () {
    test('a half chapter: one correction puts every later chapter right', () {
      expect(_match(_n(1, 9), half), [
        ..._n(1, 5),
        ..._n(6, 8),
        '-',
      ], reason: 'without a correction nothing changed');
      expect(_match(_n(1, 9), half, {'Chapter 6': 'Chapter 5.5'}), half);
    });

    test('an interlude, also with VII, bare numbers and track numbers', () {
      final text = [..._n(1, 5), 'Interlude', ..._n(6, 8)];
      const roman = ['I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX'];
      for (final audio in [
        _n(1, 9),
        [for (var i = 1; i <= 9; i++) '$i'],
        [for (var i = 1; i <= 9; i++) 'Track 0$i'],
        roman,
        // The book's title in every file name is no real name.
        [for (var i = 1; i <= 9; i++) 'Dracula - Chapter $i'],
      ]) {
        expect(_match(audio, text, {audio[5]: 'Interlude'}), text);
      }
    });

    test('the moved rows are not "to check"', () {
      final r = alignChapters(_n(1, 9), half, fixed: {5: 5});
      expect(r.summary.text, '9 of 9 audio chapters matched');
      expect(r.pairFor(6)!.confidence, kCountedScore);
    });

    test('two extra chapters in the text: the count takes in the second', () {
      final text = [
        ..._n(1, 3),
        'Chapter 3.5',
        ..._n(4, 6),
        'Interlude',
        ..._n(7, 9),
      ];
      expect(_match(_n(1, 11), text, {'Chapter 4': 'Chapter 3.5'}), text);
    });

    test('a second correction starts a new count', () {
      // The audio leaves out text chapter 7 without a gap in its numbers.
      final text = [..._n(1, 3), 'Interlude', ..._n(4, 12)];
      expect(
        _match(_n(1, 11), text, {
          'Chapter 4': 'Interlude',
          'Chapter 8': 'Chapter 8',
        }),
        [..._n(1, 3), 'Interlude', ..._n(4, 6), ..._n(8, 11)],
      );
      expect(
        _match(_n(1, 11), text, {
          'Chapter 4': 'Interlude',
          'Chapter 9': 'Chapter 10',
        }),
        [..._n(1, 3), 'Interlude', ..._n(4, 7), ..._n(10, 12)],
      );
    });

    test('a correction in the middle of moved rows', () {
      final text = [..._n(1, 3), 'Interlude', ..._n(4, 9)];
      expect(
        _match(_n(1, 8), text, {
          'Chapter 4': 'Interlude',
          'Chapter 6': 'Chapter 6',
        }),
        [..._n(1, 3), 'Interlude', 'Chapter 4', ..._n(6, 8)],
        reason: 'the numbers agree again from chapter 6 on',
      );
    });

    test('the audio has an extra chapter the text lacks', () {
      expect(
        _match(_n(1, 8), _n(1, 7), {
          'Chapter 4': null,
          'Chapter 5': 'Chapter 4',
        }),
        [..._n(1, 3), '-', ..._n(4, 7)],
      );
    });

    test('past the end of the text the rest has no match', () {
      expect(_match(_n(1, 6), _n(1, 6), {'Chapter 3': 'Chapter 5'}), [
        'Chapter 1',
        'Chapter 2',
        'Chapter 5',
        'Chapter 6',
        '-',
        '-',
      ]);
    });

    test('past the end of the audio the rest of the text is free', () {
      final r = alignChapters(_n(1, 6), _n(1, 9), fixed: {4: 2});
      expect(r.textFor(5), 3);
      expect(r.unmatchedText, [4, 5, 6, 7, 8]);
    });

    test('titles that say nothing, matched by order', () {
      final text = ['The Arrival', 'Snow', 'Letters', 'The Key', 'Home'];
      final audio = [for (var i = 1; i <= 5; i++) 'Track 0$i'];
      expect(_match(audio, text, {'Track 02': 'Letters'}), [
        'The Arrival',
        'Letters',
        'The Key',
        'Home',
        '-',
      ]);
    });

    test('over the limit the rows move by position and stay "to check"', () {
      const n = kMaxAlignChapters + 5;
      final r = alignChapters(
        List.filled(n, 'x'),
        List.filled(n, 'y'),
        fixed: {2: 4},
      );
      expect(r.textFor(1), 1);
      expect(r.textFor(3), 5);
      expect(r.pairFor(3)!.uncertain, isTrue);
      expect(r.textFor(n - 3), n - 1);
      expect(r.textFor(n - 2), isNull);
    });
  });

  group('a correction that moves nothing', () {
    test('back to the automatic match', () {
      final before = _match(_n(1, 9), half);
      expect(_match(_n(1, 9), half, {'Chapter 6': 'Chapter 6'}), before);
    });

    test('a hole between right matches', () {
      final audio = [..._n(1, 4), 'The Wolf', ..._n(6, 9)];
      final text = [..._n(1, 4), 'Wolves', ..._n(6, 9)];
      expect(_match(audio, text)[4], '-');
      expect(_match(audio, text, {'The Wolf': 'Wolves'}), text);
    });

    test('a longer hole is filled in order, up to the next match', () {
      final audio = ['One Day', 'A Dog', 'A Cat', 'A Bird', ..._n(5, 8)];
      final text = ['Ein Tag', 'Hund', 'Katze', 'Vogel', ..._n(5, 8)];
      expect(_match(audio, text).take(4), everyElement('-'));
      expect(_match(audio, text, {'One Day': 'Ein Tag'}), text);
    });

    test('"No match" changes only its own row', () {
      final fixed = <String, String?>{'Chapter 6': 'Chapter 5.5'};
      final moved = _match(_n(1, 9), half, fixed);
      expect(_match(_n(1, 9), half, {...fixed, 'Chapter 8': null}), [
        ...moved.take(7),
        '-',
        moved.last,
      ]);
      expect(_match(_n(1, 9), half, {'Chapter 3': null}), [
        for (final t in _match(_n(1, 9), half)) t == 'Chapter 3' ? '-' : t,
      ]);
    });
  });

  group('real names', () {
    final audio = [..._n(1, 7), 'The Storm', ..._n(9, 10)];

    test('a matching name keeps its row and the count goes on from it', () {
      final text = [
        ..._n(1, 5),
        'Chapter 5.5',
        'Chapter 6',
        'Chapter 7: The Storm',
        ..._n(8, 9),
      ];
      expect(_match(audio, text, {'Chapter 6': 'Chapter 5.5'}), text);
    });

    test('a name further on takes the count with it', () {
      final text = [
        ..._n(1, 5),
        'Interlude',
        ..._n(6, 7),
        'The Storm',
        ..._n(9, 10),
      ];
      expect(_match(audio, text, {'Chapter 6': 'Interlude'}), [
        ..._n(1, 5),
        'Interlude',
        'Chapter 6',
        'The Storm',
        ..._n(9, 10),
      ]);
    });

    test('a counted row that would pass the name has no match', () {
      final text = [..._n(1, 5), 'Interlude', 'The Storm', ..._n(9, 12)];
      expect(_match(audio, text, {'Chapter 6': 'Interlude'}), [
        ..._n(1, 5),
        'Interlude',
        '-',
        'The Storm',
        ..._n(9, 10),
      ]);
    });

    test('a book of named chapters: nothing else moves', () {
      final names = ['Dawn', 'The Road', 'Salt', 'Two Letters', 'Home'];
      expect(_match(names, names, {'The Road': 'Dawn'}), [
        '-',
        'Dawn',
        ...names.skip(2),
      ]);
    });

    test('"Interlude" more than once keeps each row', () {
      final audio = [
        ..._n(1, 3),
        'Interlude',
        ..._n(5, 7),
        'Interlude',
        'Chapter 9',
      ];
      final text = [
        'Chapter 1',
        'Chapter 1.5',
        'Chapter 2',
        'Interlude',
        ..._n(3, 5),
        'Interlude',
        'Chapter 6',
      ];
      expect(_match(audio, text, {'Chapter 2': 'Chapter 1.5'}), text);
    });

    test('a name the text gives to another chapter is "to check"', () {
      final r = alignChapters(
        ['Chapter 1', 'Chapter 2', 'Chapter 3: The Garden'],
        ['Chapter 1', 'Prologue', 'Chapter 2: The Mill', 'Chapter 3'],
        fixed: {1: 1},
      );
      expect(r.textFor(2), 2);
      expect(r.pairFor(2)!.uncertain, isTrue);
    });
  });

  group('front and back matter', () {
    test('credits, contents and notes stay out of the count', () {
      final audio = ['Opening credits', ..._n(1, 7), 'End credits'];
      final text = [
        'Title page',
        'Contents',
        ..._n(1, 3),
        'Interlude',
        ..._n(4, 6),
        'Notes',
        'About the author',
      ];
      expect(_match(audio, text, {'Chapter 4': 'Interlude'}), [
        '-',
        ..._n(1, 3),
        'Interlude',
        ..._n(4, 6),
        '-',
      ]);
    });

    test('an afterword on both sides keeps its match', () {
      final audio = [..._n(1, 6), 'Afterword'];
      final text = [..._n(1, 2), 'Interlude', ..._n(3, 5), 'Afterword'];
      expect(_match(audio, text, {'Chapter 3': 'Interlude'}), text);
    });

    test('credits matched to a title page move nothing', () {
      final audio = ['Opening credits', ..._n(1, 3)];
      final text = ['Title page', ..._n(1, 3)];
      expect(_match(audio, text, {'Opening credits': 'Title page'}), text);
    });

    test('a chapter matched to the introduction moves the rest', () {
      final text = ['Introduction', ..._n(1, 4)];
      expect(_match(_n(1, 5), text, {'Chapter 1': 'Introduction'}), text);
    });

    test('part headings use up no audio chapter', () {
      final text = [
        'PART ONE',
        ..._n(1, 2),
        'Interlude',
        'Chapter 3',
        'PART TWO',
        ..._n(4, 5),
      ];
      expect(_match(_n(1, 6), text, {'Chapter 3': 'Interlude'}), [
        ..._n(1, 2),
        'Interlude',
        ..._n(3, 5),
      ]);
    });
  });

  test('an abridged recording: a jump in its numbers is kept', () {
    final audio = [..._n(1, 3), ..._n(7, 9)];
    final text = ['Prologue', ..._n(1, 9)];
    expect(_match(audio, text, {'Chapter 1': 'Prologue'}), [
      'Prologue',
      ..._n(1, 2),
      ..._n(6, 8),
    ]);
  });

  group('manual rows that go back', () {
    test('both stay and the count follows the nearest one', () {
      // The interlude is read early.
      final text = [..._n(1, 6), 'Interlude', 'Chapter 7'];
      expect(
        _match(_n(1, 8), text, {
          'Chapter 4': 'Interlude',
          'Chapter 5': 'Chapter 4',
        }),
        [..._n(1, 3), 'Interlude', ..._n(4, 7)],
      );
    });

    test('an earlier automatic row that would cross has no match', () {
      expect(_match(_n(1, 6), _n(1, 6), {'Chapter 5': 'Chapter 3'}), [
        'Chapter 1',
        'Chapter 2',
        '-',
        '-',
        'Chapter 3',
        'Chapter 4',
      ]);
    });
  });

  group('for any lists and corrections', () {
    const words = [
      'The Storm', 'Interlude', 'Prologue', 'Part Two', 'Notes', //
      'Opening credits', 'The Garden', 'Introduction', 'Track 04', '',
    ];
    List<String> list(Random r) => [
      for (var i = 1, n = 1 + r.nextInt(16); i <= n; i++)
        r.nextInt(4) == 0
            ? words[r.nextInt(words.length)]
            : 'Chapter ${i + (r.nextInt(6) == 0 ? r.nextInt(3) : 0)}',
    ];

    test('manual rows are kept, no text is used twice, automatic rows keep '
        'the order, and a correction never touches the rows before it', () {
      final r = Random(328);
      for (var round = 0; round < 3000; round++) {
        final audio = list(r);
        final text = list(r);
        final fixed = <int, int?>{};
        for (var k = r.nextInt(4); k > 0; k--) {
          final t = r.nextInt(5) == 0 ? null : r.nextInt(text.length);
          if (t == null || !fixed.containsValue(t)) {
            fixed[r.nextInt(audio.length)] = t;
          }
        }
        final why = '$audio\n$text\n$fixed';
        final rule = ManualShift.of(audio, text);
        final got = rule.align(fixed);
        final rows = matchRowsOf(got, fixed);
        final used = [for (final p in got.pairs) p.text];
        expect(used.toSet(), hasLength(used.length), reason: why);
        fixed.forEach((a, t) => expect(rows[a].text, t, reason: why));

        final goesBack = _goesBack(fixed);
        if (!goesBack) {
          expect(used, [...used]..sort(), reason: why);
        }

        final a = r.nextInt(audio.length);
        final t = r.nextInt(text.length);
        if (fixed.entries.any((e) => e.key != a && e.value == t)) continue;
        final next = {...fixed, a: t};
        final after = matchRowsOf(rule.align(next), next);
        if (!fixed.containsKey(a)) {
          for (var i = 0; i < a; i++) {
            final was = rows[i].text;
            if (was != null && was >= t && !rows[i].manual) {
              expect(after[i].text, isNull, reason: '$why + $a -> $t');
            } else {
              expect(after[i].text, was, reason: '$why + $a -> $t');
            }
          }
        }
        // "No match" on an automatic row changes only that row.
        if (!rows[a].manual) {
          final none = {...fixed, a: null};
          final cleared = matchRowsOf(rule.align(none), none);
          expect(changedMatches(rows, cleared), [
            if (rows[a].text != null) a,
          ], reason: '$why, no match $a');
        }
      }
    });
  });
}

bool _goesBack(Map<int, int?> fixed) {
  var last = -1;
  for (final a in fixed.keys.toList()..sort()) {
    final t = fixed[a];
    if (t == null) continue;
    if (t < last) return true;
    last = t;
  }
  return false;
}
