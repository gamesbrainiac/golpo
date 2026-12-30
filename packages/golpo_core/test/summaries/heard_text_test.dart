// The heard text by chapters and the passages for a name
// (add-book-summaries 3.1, design D5, D6, D14). Every test also checks that
// nothing after the audio that was played comes out.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

const _sec = 1000;
const _min = 60 * _sec;

/// Paragraphs of 50 words and chapters of 20 paragraphs, 10 minutes each: a
/// paragraph takes 30 seconds. The first word of each says where it is.
const _chapterMs = 10 * _min;

String _paragraph(int chapter, int paragraph, [String? extra]) => [
  'c${chapter}p$paragraph',
  ?extra,
  for (var w = 0; w < 49; w++) 'word',
].take(50).join(' ');

TextChapter _chapter(
  int i, {
  String? title,
  int paragraphs = 20,
  Map<int, String> names = const {},
}) => TextChapter(
  id: 'c$i',
  title: title ?? 'Chapter ${i + 1}',
  blocks: [
    for (var p = 0; p < paragraphs; p++)
      ParagraphBlock([TextRun(_paragraph(i, p, names[p]))]),
  ],
);

MatchRow _row(
  int audio,
  int? text, {
  bool manual = false,
  bool uncertain = false,
  double confidence = 1,
}) => MatchRow(
  audio: audio,
  text: text,
  confidence: text == null ? 0 : confidence,
  uncertain: uncertain,
  manual: manual,
);

/// A book of [text] whose audio chapters last [lengths].
final class _Book {
  _Book(
    this.text, {
    List<int>? lengths,
    List<MatchRow>? matches,
    this.points = const {},
    this.origin = AudioChapterOrigin.metadata,
    this.wholeBookOn = false,
    this.shiftFrom,
  }) : index = buildWordIndex(
         TextDocument(converterVersion: 1, chapters: text),
       ),
       lengths = lengths ?? [for (final _ in text) _chapterMs],
       matches = matches ?? [for (var i = 0; i < text.length; i++) _row(i, i)];

  final List<TextChapter> text;
  final WordIndex index;
  final List<int> lengths;
  final List<MatchRow> matches;
  final Map<int, List<(int ms, int word)>> points;
  final AudioChapterOrigin origin;
  final bool wholeBookOn;
  final int? shiftFrom;

  int get duration => lengths.fold(0, (a, b) => a + b);

  AudioChapterList get audio {
    var at = 0;
    return AudioChapterList.ready(
      origin: origin,
      titlesSynthetic: false,
      chapters: [
        for (final (i, ms) in lengths.indexed)
          AudioChapter(
            index: i,
            title: '$i',
            start: Duration(milliseconds: at),
            end: Duration(milliseconds: at += ms),
          ),
      ],
    );
  }

  Future<HeardText> heard(List<PlayedSpan> played) async => HeardText(
    textId: 't',
    plan: await planHeardText(
      played: played,
      audio: audio,
      matches: matches,
      index: index,
      shiftFrom: shiftFrom,
      estimate: (audioChapter, durationMs, textChapter) async =>
          buildChapterEstimate(
            index: index,
            origin: origin,
            durationMs: durationMs,
            textChapter: textChapter,
            wholeBook: wholeBookOn,
            points: [
              for (final (ms, word)
                  in points[audioChapter] ?? const <(int, int)>[])
                TextCorrectionPoint(
                  bookId: 'x',
                  audioChapterId: '$audioChapter',
                  audioMs: ms,
                  textBlock: 0,
                  wordOffset: word,
                  createdAt: DateTime.utc(2026),
                ),
            ],
          ),
    ),
    index: index,
    loadChapter: (i) async => text[i],
  );
}

/// What comes out, as "c0p0-19" for each unbroken piece.
Future<List<String>> _places(HeardText heard) async {
  final out = <String>[];
  for (final s in heard.plan.sections) {
    final numbers = [
      for (final p in (await heard.paragraphsOf(s))!)
        if (RegExp(r'^c\d+p(\d+)').firstMatch(p) case final m?)
          int.parse(m[1]!),
    ];
    var first = 0;
    for (var i = 1; i <= numbers.length; i++) {
      if (i < numbers.length && numbers[i] == numbers[i - 1] + 1) continue;
      out.add('c${s.textChapter}p${numbers[first]}-${numbers[i - 1]}');
      first = i;
    }
  }
  return out;
}

PlayedSpan _to(int ms) => PlayedSpan(0, ms);

void main() {
  group('chapters', () {
    test('a book not started gives nothing', () async {
      final heard = await _Book([_chapter(0), _chapter(1)]).heard(const []);
      expect(heard.plan.isEmpty, isTrue);
      expect(heard.plan.leftOut, isEmpty);
      expect(
        await heard.passagesFor('word', budget: 1000),
        isA<NameNotHeard>(),
      );
    });

    test('the middle of a chapter: up to the cautious end', () async {
      // At 5:00 of chapter 2 the estimate is at paragraph 9 of 20. It is
      // taken 30 seconds earlier, in paragraph 8, which is left out.
      final heard = await _Book([for (var i = 0; i < 3; i++) _chapter(i)])
          .heard([_to(_chapterMs + 5 * _min)]);
      expect(await _places(heard), ['c0p0-19', 'c1p0-7']);
      expect([for (final s in heard.plan.sections) s.complete], [true, false]);
    });

    test('never past the audio, at any place of the chapter', () async {
      final book = _Book([_chapter(0), _chapter(1)]);
      var most = -1;
      for (var ms = 0; ms < _chapterMs - HeardMargins.endMs; ms += 7 * _sec) {
        final places = await _places(await book.heard([_to(ms)]));
        final last = places.isEmpty
            ? -1
            : int.parse(places.single.split('-')[1]);
        // The last paragraph was over at least the margin ago.
        expect((last + 1) * 30 * _sec, lessThanOrEqualTo(ms), reason: '$ms');
        expect(last, greaterThanOrEqualTo(most));
        most = last;
      }
      expect(most, 16, reason: 'a tenth and a paragraph behind the end');
    });

    test('a correction point makes the end closer', () async {
      const long = 100 * _min;
      final text = [_chapter(0, paragraphs: 200)];
      final far = await _Book(text, lengths: [long]).heard([_to(80 * _min)]);
      // Eight minutes earlier.
      expect(await _places(far), ['c0p0-142']);
      final near = await _Book(
        text,
        lengths: [long],
        points: {
          0: [(79 * _min, 7000)],
        },
      ).heard([_to(80 * _min)]);
      // The point is at the end of paragraph 139. Only 30 seconds count from
      // it, so the end is taken at 79:30, in paragraph 141.
      expect(await _places(near), ['c0p0-140']);
    });

    test('a chapter without a match is left out and named', () async {
      final heard = await _Book(
        [_chapter(0), _chapter(1), _chapter(2)],
        matches: [_row(0, 0), _row(1, null), _row(2, 2)],
      ).heard([_to(3 * _chapterMs)]);
      expect(await _places(heard), ['c0p0-19', 'c2p0-19']);
      expect(heard.plan.leftOut, {1: LeftOutReason.noText});
    });

    test('an interlude without audio never appears', () async {
      // Text: 1, 2, interlude, 3. The audio has only the numbered ones.
      final heard = await _Book(
        [
          _chapter(0),
          _chapter(1),
          _chapter(2, title: 'Interlude'),
          _chapter(3, title: 'Chapter 3'),
        ],
        lengths: List.filled(3, _chapterMs),
        matches: [_row(0, 0), _row(1, 1), _row(2, 3)],
      ).heard([_to(2 * _chapterMs + 5 * _min)]);
      expect(await _places(heard), ['c0p0-19', 'c1p0-19', 'c3p0-7']);
    });

    test('after a suspected shift nothing until it is answered', () async {
      final heard = await _Book(
        [for (var i = 0; i < 5; i++) _chapter(i)],
        lengths: List.filled(4, _chapterMs),
        matches: [_row(0, 0), _row(1, 1), _row(2, 3), _row(3, 4)],
        shiftFrom: 2,
      ).heard([_to(3 * _chapterMs + 5 * _min)]);
      expect(await _places(heard), ['c0p0-19', 'c1p0-19']);
      expect(heard.plan.leftOut, {
        2: LeftOutReason.shiftSuspected,
        3: LeftOutReason.shiftSuspected,
      });
    });

    test('chapters matched out of order follow the audio', () async {
      final heard = await _Book(
        [for (var i = 0; i < 4; i++) _chapter(i)],
        matches: [
          _row(0, 0),
          _row(1, 3, manual: true),
          _row(2, 1, manual: true),
          _row(3, 2),
        ],
      ).heard([_to(2 * _chapterMs + 5 * _min)]);
      expect(await _places(heard), ['c0p0-19', 'c3p0-19', 'c1p0-7']);
    });

    test('a match to check gives nothing, one set by hand does', () async {
      final text = [_chapter(0), _chapter(1), _chapter(2)];
      final heard = await _Book(
        text,
        matches: [
          _row(0, 0),
          _row(1, 1, uncertain: true, confidence: 0.9),
          _row(2, 2, confidence: 0.5),
        ],
      ).heard([_to(3 * _chapterMs)]);
      expect(await _places(heard), ['c0p0-19']);
      expect(
        heard.plan.leftOut.values,
        everyElement(LeftOutReason.uncertainMatch),
      );
      final byHand = await _Book(
        text,
        matches: [
          for (var i = 0; i < 3; i++) _row(i, i, manual: true, confidence: 0.5),
        ],
      ).heard([_to(3 * _chapterMs)]);
      expect(byHand.plan.sections, hasLength(3));
    });

    test('two audio chapters for one text chapter', () async {
      final book = _Book(
        [_chapter(0), _chapter(1, paragraphs: 40), _chapter(2), _chapter(3)],
        lengths: List.filled(5, _chapterMs),
        matches: [
          _row(0, 0),
          _row(1, 1, manual: true),
          _row(2, 1, manual: true),
          _row(3, 2),
          _row(4, 3),
        ],
      );
      final first = await book.heard([_to(2 * _chapterMs)]);
      expect(await _places(first), ['c0p0-19']);
      expect(first.plan.leftOut, {1: LeftOutReason.sharedText});
      final both = await book.heard([_to(3 * _chapterMs)]);
      expect(await _places(both), ['c0p0-19', 'c1p0-39']);
      expect(both.plan.sections.last.audioChapter, 2);
    });

    test('a text chapter that holds more than the audio reads', () async {
      // The whole book in one text chapter, matched to the first of many
      // audio chapters.
      final whole = await _Book(
        [_chapter(0, paragraphs: 2000)],
        matches: [_row(0, 0), for (var i = 1; i < 9; i++) _row(i, null)],
        lengths: List.filled(9, _chapterMs),
      ).heard([_to(_chapterMs)]);
      expect(whole.plan.isEmpty, isTrue);
      expect(whole.plan.leftOut, {0: LeftOutReason.doesNotFit});
      // Two chapters in one, seen by the pace of the others.
      final double = await _Book([
        _chapter(0),
        _chapter(1, paragraphs: 40),
        _chapter(2),
        _chapter(3),
      ]).heard([_to(3 * _chapterMs)]);
      expect(await _places(double), ['c0p0-19', 'c2p0-19']);
      expect(double.plan.leftOut, {1: LeftOutReason.doesNotFit});
    });

    test('front and back matter', () async {
      final text = [
        _chapter(0, title: 'Contents'),
        _chapter(1, title: 'Preface'),
        TextChapter(
          id: 'c2',
          title: 'Chapter 1',
          blocks: [
            const HeadingBlock(1, [TextRun('Chapter 1')]),
            const ParagraphBlock([TextRun('Produced by some volunteers')]),
            for (var p = 0; p < 20; p++)
              ParagraphBlock([TextRun(_paragraph(2, p))]),
            const TextImageBlock(path: 'img/a.png', altText: 'A map'),
            const HeadingBlock(1, [TextRun('Notes')]),
            const ParagraphBlock([TextRun('The butler did it.')]),
          ],
        ),
        _chapter(3, title: 'Afterword'),
      ];
      final book = _Book(
        text,
        lengths: List.filled(3, _chapterMs),
        matches: [_row(0, 1), _row(1, 2), _row(2, null)],
      );
      final heard = await book.heard([_to(3 * _chapterMs)]);
      expect(await _places(heard), ['c1p0-19', 'c2p0-19']);
      expect(
        [for (final s in heard.plan.sections) s.matter],
        [MatterPlacement.front, MatterPlacement.body],
      );
      final story = await heard.paragraphsOf(heard.plan.sections.last);
      expect(story, hasLength(21));
      expect(story!.first, 'Chapter 1');
      expect(
        await heard.passagesFor('butler', budget: 99),
        isA<NameNotHeard>(),
      );
    });

    test('a jump ahead and back', () async {
      final book = _Book([for (var i = 0; i < 6; i++) _chapter(i)]);
      final before = await book.heard([_to(5 * _min)]);
      // Looked into chapter 6 for 20 seconds.
      final looked = await book.heard([
        _to(5 * _min),
        const PlayedSpan(
          5 * _chapterMs + 2 * _min,
          5 * _chapterMs + 140 * _sec,
        ),
      ]);
      expect(looked.plan.sections, before.plan.sections);
      // Listened there for five minutes: that was heard, what lies between
      // was not.
      final listened = await book.heard([
        _to(5 * _min),
        const PlayedSpan(5 * _chapterMs + 2 * _min, 5 * _chapterMs + 7 * _min),
        const PlayedSpan(5 * _min, 6 * _min),
      ]);
      // From 2:30 (after paragraph 4, where it falls) to 6:18.
      expect(await _places(listened), ['c0p0-9', 'c5p5-11']);
      expect(listened.plan.sections.last.complete, isFalse);
    });

    test('jumping back keeps the furthest place', () async {
      final heard = await _Book([
        _chapter(0),
        _chapter(1),
      ]).heard([_to(_chapterMs + 5 * _min), const PlayedSpan(_min, 2 * _min)]);
      expect(await _places(heard), ['c0p0-19', 'c1p0-7']);
    });

    test('a finished book gives all of it', () async {
      final book = _Book([for (var i = 0; i < 4; i++) _chapter(i)]);
      final heard = await book.heard([_to(book.duration - 2 * _sec)]);
      expect(await _places(heard), [for (var i = 0; i < 4; i++) 'c${i}p0-19']);
      expect(heard.plan.sections.every((s) => s.complete), isTrue);
    });

    test('several audio files as chapters', () async {
      final heard =
          await _Book([
            for (var i = 0; i < 3; i++) _chapter(i),
          ], origin: AudioChapterOrigin.files).heard([
            const PlayedSpan(0, 7 * _min),
            const PlayedSpan(7 * _min, 15 * _min),
          ]);
      expect(await _places(heard), ['c0p0-19', 'c1p0-7']);
    });

    test('a chapter that was matched again', () async {
      final text = [_chapter(0), _chapter(1), _chapter(2)];
      const played = [PlayedSpan(0, _chapterMs + 5 * _min)];
      final before = await _Book(text).heard(played);
      final after = await _Book(
        text,
        matches: [_row(0, 0), _row(1, 2, manual: true), _row(2, null)],
      ).heard(played);
      expect(await _places(before), ['c0p0-19', 'c1p0-7']);
      expect(await _places(after), ['c0p0-19', 'c2p0-7']);
      expect(after.plan.sections.first, before.plan.sections.first);
      expect(after.plan.sections.last, isNot(before.plan.sections.last));
    });

    test('a match to a text chapter that is gone', () async {
      final heard = await _Book(
        [_chapter(0)],
        lengths: [_chapterMs, _chapterMs],
        matches: [_row(0, 0), _row(1, 7)],
      ).heard([_to(2 * _chapterMs)]);
      expect(heard.plan.leftOut, {1: LeftOutReason.noText});
    });

    test('a very short chapter only when it is over', () async {
      final book = _Book(
        [_chapter(0, paragraphs: 1), _chapter(1)],
        lengths: [40 * _sec, _chapterMs],
      );
      expect((await book.heard([_to(30 * _sec)])).plan.isEmpty, isTrue);
      expect(await _places(await book.heard([_to(40 * _sec)])), ['c0p0-0']);
    });

    test('lengths that are not known', () async {
      final book = _Book([_chapter(0)]);
      final plan = await planHeardText(
        played: [_to(_min)],
        audio: AudioChapterList.ready(
          origin: AudioChapterOrigin.files,
          titlesSynthetic: true,
          offsetsKnown: false,
          chapters: const [
            AudioChapter(index: 0, title: 'a', start: null, end: null),
          ],
        ),
        matches: [_row(0, 0)],
        index: book.index,
        estimate: (_, _, _) => throw StateError('not asked'),
      );
      expect(plan.isEmpty, isTrue);
      expect(plan.leftOut, {0: LeftOutReason.noEstimate});
    });

    group('one long file without chapters', () {
      _Book book({required bool on}) => _Book(
        [
          _chapter(0, title: 'Contents'),
          _chapter(1),
          _chapter(2),
          _chapter(3, title: 'Afterword'),
        ],
        lengths: [2 * _chapterMs],
        matches: [_row(0, null)],
        origin: AudioChapterOrigin.wholeBook,
        wholeBookOn: on,
      );

      test('with the estimate on', () async {
        // 15:00 less a tenth: 13:30, paragraph 6 of the second chapter.
        final heard = await book(on: true).heard([_to(15 * _min)]);
        expect(await _places(heard), ['c1p0-19', 'c2p0-5']);
      });

      test('with it off only when all was heard', () async {
        final part = await book(on: false).heard([_to(15 * _min)]);
        expect(part.plan.isEmpty, isTrue);
        expect(part.plan.leftOut, {0: LeftOutReason.noEstimate});
        final all = await book(on: false).heard([_to(20 * _min)]);
        expect(await _places(all), ['c1p0-19', 'c2p0-19']);
      });
    });
  });

  group('passages for a name', () {
    _Book book() => _Book([
      _chapter(0, names: {2: 'Syme', 5: 'Symes'}),
      _chapter(1, names: {1: 'SYME’s', 4: 'syme', 6: 'Syme', 15: 'Syme'}),
      _chapter(2, names: {0: 'Gregory'}),
    ]);
    List<String> where(NameSearchResult r) => [
      for (final p in (r as NameFound).passages) 'c${p.textChapter}p${p.block}',
    ];

    test('those heard, in the order of the book', () async {
      final heard = await book().heard([_to(_chapterMs + 5 * _min)]);
      final found = await heard.passagesFor('Syme', budget: 10000);
      expect(where(found), ['c0p2', 'c1p1', 'c1p4', 'c1p6']);
      expect((found as NameFound).total, 4);
      expect(found.passages.any((p) => p.shortened), isFalse);
    });

    test('a name that comes later does not occur', () async {
      final heard = await book().heard([_to(2 * _chapterMs)]);
      expect(
        await heard.passagesFor('Gregory', budget: 9),
        isA<NameNotHeard>(),
      );
      expect(await heard.passagesFor('  ', budget: 9), isA<NameNotHeard>());
    });

    test('the first and latest when not all fit', () async {
      final heard = await book().heard([_to(2 * _chapterMs)]);
      Future<List<String>> within(int budget) async =>
          where(await heard.passagesFor('Syme', budget: budget));
      expect(await within(50), ['c0p2']);
      expect(await within(149), ['c0p2', 'c1p15']);
      expect(await within(150), ['c0p2', 'c1p1', 'c1p15']);
      expect(await within(200), ['c0p2', 'c1p1', 'c1p6', 'c1p15']);
      expect(
        where(await heard.passagesFor('Syme', budget: 2, cost: (_) => 1)),
        ['c0p2', 'c1p15'],
      );
    });

    test('a paragraph longer than the budget is cut around the name', () async {
      final text = '${'before ' * 700}Syme ${'after ' * 300}';
      final heard = await _Book([
        TextChapter(
          id: 'c0',
          title: 'Chapter 1',
          blocks: [
            ParagraphBlock([TextRun(text)]),
          ],
        ),
      ]).heard([_to(_chapterMs)]);
      final found = await heard.passagesFor('Syme', budget: 100) as NameFound;
      expect(found.passages.single.shortened, isTrue);
      expect(found.passages.single.text, contains('Syme'));
      expect(countWords(found.passages.single.text), lessThanOrEqualTo(100));
      final none = await heard.passagesFor('Syme', budget: 0) as NameFound;
      expect(none.passages, isEmpty);
      expect(none.total, 1);
    });

    test('a chapter that cannot be read is not "does not occur"', () async {
      final b = book();
      final plan = (await b.heard([_to(2 * _chapterMs)])).plan;
      for (final wrong in [null, _chapter(1, paragraphs: 3), _chapter(9)]) {
        final heard = HeardText(
          textId: 't',
          plan: plan,
          index: b.index,
          loadChapter: (i) async => i == 1 ? wrong : b.text[i],
        );
        expect(
          await heard.passagesFor('Syme', budget: 100),
          isA<HeardTextUnreadable>(),
        );
        expect(await heard.paragraphsOf(plan.sections.last), isNull);
      }
    });

    test('nothing prints the text', () async {
      final heard = await book().heard([_to(_chapterMs)]);
      final found = await heard.passagesFor('Syme', budget: 100) as NameFound;
      expect(
        '${found.passages} $found ${heard.plan.sections} $heard',
        isNot(contains('word')),
      );
    });
  });

  test('500,000 words do not block', () async {
    // 50 chapters of 100 paragraphs of 100 words, the name in each hundredth.
    final book = _Book([
      for (var c = 0; c < 50; c++)
        TextChapter(
          id: 'c$c',
          title: 'Chapter ${c + 1}',
          blocks: [
            for (var p = 0; p < 100; p++)
              ParagraphBlock([
                TextRun(
                  [
                    for (var w = 0; w < 100; w++)
                      w == 50 && p == 7 ? 'Zoë’s' : 'wörd$w,',
                  ].join(' '),
                ),
              ]),
          ],
        ),
    ], lengths: List.filled(50, 60 * _min));
    final heard = await book.heard([_to(book.duration)]);
    await heard.passagesFor('warm up', budget: 1);

    var longest = Duration.zero;
    var last = Duration.zero;
    final watch = Stopwatch()..start();
    final timer = Timer.periodic(const Duration(milliseconds: 1), (_) {
      final gap = watch.elapsed - last;
      if (gap > longest) longest = gap;
      last = watch.elapsed;
    });
    final found = await heard.passagesFor('zoe', budget: 3000) as NameFound;
    final search = watch.elapsed;
    for (final s in heard.plan.sections) {
      await heard.paragraphsOf(s);
    }
    final all = watch.elapsed;
    timer.cancel();

    expect((found.total, found.passages.length), (50, 30));
    printOnFailure('search $search, all $all, longest block $longest');
    expect(search, lessThan(budget(const Duration(seconds: 3))));
    expect(longest, lessThan(budget(const Duration(milliseconds: 100))));
  });
}
