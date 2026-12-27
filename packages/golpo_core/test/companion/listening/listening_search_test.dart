// The search by listening (LOC-201): what it finds, what it leaves unsure and
// what it never does.
@Timeout(Duration(seconds: 30))
library;

import 'dart:isolate';
import 'dart:math';

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../support/listening_support.dart';

Matcher _unsure(ListeningUnsureReason reason) =>
    isA<ListeningUnsure>().having((r) => r.reason, 'reason', reason);

Matcher _nothing(ListeningNothingReason reason) =>
    isA<ListeningNothing>().having((r) => r.reason, 'reason', reason);

Matcher _foundAt(int chapter, int word) => isA<ListeningFound>()
    .having((r) => r.chapter, 'chapter', chapter)
    .having((r) => r.wordOffset, 'wordOffset', word);

HeardWindow _say(String text, {int startMs = 0}) =>
    windowOf(text.split(' '), startMs: startMs);

/// [count] words that are nowhere else, from [seed].
List<String> _filler(int seed, int count) {
  final random = Random(seed);
  const syllables = [
    'ba', 'do', 'ki', 'lu', 'me', 'no', 'pra', 'sti', 'ta', 'vor', //
  ];
  return [
    for (var i = 0; i < count; i++)
      [for (var k = 0; k < 3; k++) syllables[random.nextInt(syllables.length)]]
          .join(),
  ];
}

String _text(int seed, int count) => _filler(seed, count).join(' ');

void main() {
  late ListeningBook beacon;
  setUpAll(() async => beacon = await beaconBook());

  int longest() {
    var best = 0;
    for (var c = 0; c < beacon.words.length - 3; c++) {
      if (beacon.words[c].length > beacon.words[best].length) best = c;
    }
    return best;
  }

  group('a place in the matched chapter', () {
    test('is the last heard word with its audio time and block', () async {
      final c = longest();
      final estimate = beacon.estimateFor(c);
      final heard = windowOf(
        beacon.words[c].sublist(300, 335),
        startMs: 300 * msPerWord,
      );
      final result = await beacon.find(heard, estimate: estimate);
      expect(result, _foundAt(c, 335));
      result as ListeningFound;
      expect(result.audioMs, 335 * msPerWord);
      expect(result.block, beacon.index.chapters[c].blockOfWord(335));
      expect(result.zone, ListeningZone.nearEstimate);
      expect(result.outsideMatchedChapter, isFalse);
      expect(result.confidence, greaterThan(0.9));
      expect(result.correctionWordFor(estimate), 335);
      expect(beacon.read, [c], reason: 'no other chapter is read');
      expect(result.bodyWordOffset, isNotNull);
      expect(beacon.index.locateBodyWord(result.bodyWordOffset!), (
        chapter: c,
        block: result.block,
      ));
    });

    test('a correction made of it moves the estimate there', () async {
      final c = longest();
      final total = beacon.words[c].length;
      // The narrator is 60 words behind the proportional estimate.
      const start = 360 * msPerWord;
      final result = await beacon.find(
        windowOf(beacon.words[c].sublist(300, 335), startMs: start),
        estimate: beacon.estimateFor(c),
      ) as ListeningFound;
      final map = PositionMap.withCorrections(
        chapter: beacon.index.chapters[c],
        durationMs: total * msPerWord,
        points: [
          TextCorrectionPoint(
            bookId: 'b',
            audioChapterId: '0',
            audioMs: result.audioMs,
            textBlock: result.block,
            wordOffset: result.wordOffset,
            createdAt: DateTime.utc(2026),
          ),
        ],
      );
      expect(map.wordAt(start + 35 * msPerWord), 335);
    });

    test('garbled last words give the word before them and its time', () async {
      final c = longest();
      final words = [
        ...beacon.words[c].sublist(300, 332),
        'xylophone',
        'quantum',
        'zeppelin',
      ];
      final result = await beacon.find(
        windowOf(words, startMs: 300 * msPerWord),
        estimate: beacon.estimateFor(c),
      );
      expect(result, _foundAt(c, 332));
      expect((result as ListeningFound).audioMs, 332 * msPerWord);
    });
  });

  group('without word times', () {
    test('the time is in proportion inside the window', () async {
      final c = longest();
      final result = await beacon.find(
        HeardWindow(
          words: [
            for (final w in beacon.words[c].sublist(100, 130))
              RecognisedWord(w),
            for (final w in _filler(1, 10)) RecognisedWord(w),
          ],
          startMs: 50000,
          endMs: 62000,
        ),
        estimate: beacon.estimateFor(c),
      ) as ListeningFound;
      expect(result.wordOffset, 130);
      expect(result.audioMs, 59000);
    });

    test('nonsense times stay inside the window', () async {
      final c = longest();
      final result = await beacon.find(
        HeardWindow(
          words: [
            for (final w in beacon.words[c].sublist(100, 130))
              RecognisedWord(w, startMs: 99999999, endMs: -5, confidence: 0),
          ],
          startMs: 50000,
          endMs: 62000,
        ),
        estimate: beacon.estimateFor(c),
      ) as ListeningFound;
      expect(result.audioMs, inInclusiveRange(50000, 62000));
    });
  });

  group('looking farther', () {
    test(
      'the neighbours come before the rest, and the caller is told',
      () async {
        final c = longest();
        final estimate = beacon.estimateFor(c - 1);
        final result = await beacon.find(
          windowOf(beacon.words[c].sublist(400, 435)),
          estimate: estimate,
        );
        expect(result, _foundAt(c, 435));
        result as ListeningFound;
        expect(result.outsideMatchedChapter, isTrue);
        expect(result.zone, ListeningZone.neighbourChapter);
        expect(result.correctionWordFor(estimate), isNull);
        expect(beacon.read, unorderedEquals([c - 2, c - 1, c]));
        expect(beacon.read.first, c - 1);
      },
    );

    test('then the whole book', () async {
      final c = longest();
      final result = await beacon.find(
        windowOf(beacon.words[c].sublist(400, 435)),
        estimate: beacon.estimateFor(4),
      );
      expect(result, _foundAt(c, 435));
      expect((result as ListeningFound).zone, ListeningZone.wholeBook);
      expect(result.outsideMatchedChapter, isTrue);
      expect(beacon.read.toSet().length, beacon.read.length);
    });

    test('an unmatched chapter searches the whole book', () async {
      final c = longest();
      final result = await beacon.find(
        windowOf(beacon.words[c].sublist(400, 435)),
      );
      expect(result, _foundAt(c, 435));
      expect((result as ListeningFound).outsideMatchedChapter, isTrue);
    });

    test('a whole-book estimate gets body words', () async {
      final c = longest();
      final body = beacon.index.bodySpace;
      final before = body.startOfBlock(body.flatBlock(c, 0));
      final estimate = beacon.wholeBookEstimate();
      final result = await beacon.find(
        windowOf(
          beacon.words[c].sublist(400, 435),
          startMs: (before + 400) * msPerWord,
        ),
        estimate: estimate,
      );
      expect(result, _foundAt(c, 435));
      result as ListeningFound;
      expect(result.outsideMatchedChapter, isFalse);
      expect(result.correctionWordFor(estimate), before + 435);
      expect(beacon.read, [c]);
    });
  });

  group('repeated passages', () {
    const chorus =
        'heigh ho sing heigh ho unto the green holly most friendship is '
        'feigning most loving mere folly then heigh ho the holly this life is '
        'most jolly';

    test('two equal places near the estimate are unsure', () async {
      final book = ListeningBook('song', [
        chapterOf('1', [
          _text(1, 400),
          chorus,
          _text(2, 60),
          chorus,
          _text(3, 400),
        ]),
      ]);
      final result = await book.find(
        _say(chorus, startMs: 430 * msPerWord),
        estimate: book.estimateFor(0),
      );
      expect(result, _unsure(ListeningUnsureReason.severalPlaces));
    });

    test('the estimate decides when only one place is near it', () async {
      final book = ListeningBook('song', [
        chapterOf('1', [
          _text(1, 400),
          chorus,
          _text(2, 3000),
          chorus,
          _text(3, 400),
        ]),
      ]);
      for (final (start, word) in [(390, 427), (3440, 3454)]) {
        final result = await book.find(
          _say(chorus, startMs: start * msPerWord),
          estimate: book.estimateFor(0),
        );
        expect(result, _foundAt(0, word));
      }
      // Half way between them it does not.
      expect(
        await book.find(
          _say(chorus, startMs: 1900 * msPerWord),
          estimate: book.estimateFor(0),
        ),
        _unsure(ListeningUnsureReason.severalPlaces),
      );
    });

    test(
      'without an estimate equal places in two chapters are unsure',
      () async {
        final book = ListeningBook('song', [
          chapterOf('1', [_text(1, 400), chorus]),
          chapterOf('2', [_text(2, 400)]),
          chapterOf('3', [_text(3, 400), chorus]),
        ]);
        expect(
          await book.find(_say(chorus)),
          _unsure(ListeningUnsureReason.severalPlaces),
        );
      },
    );

    test('a line said again and again is unsure', () async {
      const line = 'and the little red hen said not I said the old man again';
      final book = ListeningBook('hen', [
        chapterOf('1', [_text(1, 200), for (var i = 0; i < 9; i++) line]),
      ]);
      expect(
        await book.find(_say('$line $line'), estimate: book.estimateFor(0)),
        _unsure(ListeningUnsureReason.severalPlaces),
      );
    });

    test(
      'a passage told again with changes next door is not mistaken',
      () async {
        // Mother Frost: the good girl's walk and the lazy girl's, a chapter on.
        const told =
            'then she walked on until she came to the apple tree full of red '
            'apples shake me it cried for my apples are all quite ripe';
        const again =
            'then she went away until she saw at last the apple tree full of '
            'big apples shake me it said now for my apples are all too ripe';
        final book = ListeningBook('frost', [
          chapterOf('1', [_text(1, 300), again, _text(2, 300)]),
          chapterOf('2', [_text(3, 300), told, _text(4, 300)]),
          chapterOf('3', [_text(5, 300)]),
        ]);
        final result = await book.find(
          _say(told, startMs: 300 * msPerWord),
          estimate: book.estimateFor(0),
        );
        expect(result, _foundAt(1, 300 + countWords(told)));
      },
    );

    test('a contents list does not win over the chapters', () async {
      final titles = [for (var i = 0; i < 12; i++) _text(100 + i, 4)];
      final book = ListeningBook('toc', [
        chapterOf('0', titles, title: 'The list'),
        for (var i = 0; i < 12; i++)
          chapterOf('${i + 1}', [titles[i], _text(200 + i, 300)]),
      ]);
      final heard = _say('chapter five of this book ${titles[4]}');
      for (final estimate in [null, book.estimateFor(5), book.estimateFor(9)]) {
        expect(
          await book.find(heard, estimate: estimate),
          isNot(isA<ListeningFound>()),
        );
      }
    });

    test('a phrase inside other words is not a place', () async {
      final book = ListeningBook('phrase', [
        chapterOf('1', [
          _text(1, 300),
          'good evening said the old man',
          _text(2, 300),
        ]),
      ]);
      expect(
        await book.find(
          _say('${_text(5, 14)} good evening said the old man ${_text(6, 14)}'),
          estimate: book.estimateFor(0),
        ),
        isNot(isA<ListeningFound>()),
      );
    });
  });

  group('words that are not in the text', () {
    const announcement =
        'This is a LibriVox recording. All LibriVox recordings are in the '
        'public domain. For more information or to volunteer please visit '
        'LibriVox dot org. Section five of the Beacon Second Reader by James '
        'Fassett.';

    test('the LibriVox announcement is no place', () async {
      for (final estimate in [
        null,
        for (final c in [4, 24, 40]) beacon.estimateFor(c),
      ]) {
        expect(
          await beacon.find(_say(announcement), estimate: estimate),
          isNot(isA<ListeningFound>()),
        );
      }
    });

    test('the story after it is', () async {
      const c = 24;
      final heard = _say(
        '$announcement ${beacon.words[c].sublist(0, 20).join(' ')}',
      );
      expect(
        await beacon.find(heard, estimate: beacon.estimateFor(c)),
        _foundAt(c, 20),
      );
    });

    test('another book is nothing or unsure, never a place', () async {
      final random = Random(7);
      final other = ListeningBook('other', [
        // The book's own words in another order: the hardest foreign text.
        chapterOf('1', [
          ([for (final c in beacon.words) ...c]..shuffle(random)).join(' '),
        ]),
      ]);
      for (var i = 0; i < 60; i++) {
        final from = random.nextInt(other.words[0].length - 50);
        final result = await beacon.find(
          windowOf(other.words[0].sublist(from, from + 15 + i % 36)),
          estimate: i.isEven ? null : beacon.estimateFor(4 + i % 50),
        );
        expect(result, isNot(isA<ListeningFound>()));
      }
    });

    test('too little to go on', () async {
      final estimate = beacon.estimateFor(24);
      for (final words in [
        '',
        '... — !',
        'once upon a time',
        'no no no no no no no no no no no no no no no',
      ]) {
        expect(
          await beacon.find(_say(words), estimate: estimate),
          _unsure(ListeningUnsureReason.tooFewWords),
          reason: words,
        );
        expect(beacon.read, isEmpty);
      }
    });

    test('too many wrong words', () async {
      final c = longest();
      final words = beacon.words[c].sublist(300, 330);
      final strange = _filler(3, 30);
      final result = await beacon.find(
        windowOf([
          for (var i = 0; i < 30; i++) i % 3 == 0 ? words[i] : strange[i],
        ]),
        estimate: beacon.estimateFor(c),
      );
      expect(result, isNot(isA<ListeningFound>()));
    });
  });

  group('what recognisers write differently', () {
    Future<void> finds(String printed, String heard, {int? word}) async {
      final book = ListeningBook('one', [
        chapterOf('1', [_text(1, 200), printed, _text(2, 200)]),
      ]);
      expect(
        await book.find(
          _say(heard, startMs: 200 * msPerWord),
          estimate: book.estimateFor(0),
        ),
        _foundAt(0, 200 + (word ?? countWords(printed))),
      );
    }

    test('numbers as digits', () async {
      await finds(
        'It was in the year eighteen hundred and sixty-five that my '
            'grandfather bought twenty-four sheep from a farmer',
        'It was in the year 1865 that my grandfather bought 24 sheep from a '
            'farmer',
      );
      await finds(
        'It was in the year 1865 that my grandfather bought 24 sheep from a '
            'farmer',
        'It was in the year eighteen hundred and sixty five that my '
            'grandfather bought twenty four sheep from a farmer',
      );
    });

    test('spelling, hyphens, apostrophes and names', () async {
      await finds(
        'To-day the grey-haired neighbour couldn’t recognise any one, for '
            'Catharine’s favourite colour had been Mr. Whittington’s',
        'today the gray haired neighbor couldnt recognize anyone for '
            'Catherines favorite color had been mister Wittingtons',
      );
    });
  });

  group('other languages', () {
    // Public domain openings: Kafka, Tolstoy, Natsume Soseki, the Three
    // Character Classic; the Thai and Arabic sentences were made for this.
    const texts = {
      'German': (
        'Als Gregor Samsa eines Morgens aus unruhigen Träumen erwachte, fand '
            'er sich in seinem Bett zu einem ungeheueren Ungeziefer verwandelt.',
        'als gregor samsa eines morgens aus ruhigen träumen erwachte fand er '
            'sich in seinem bett zu einem ungeheuren ungeziefer verwandelt',
      ),
      'Russian': (
        'Все счастливые семьи похожи друг на друга, каждая несчастливая семья '
            'несчастлива по-своему. Всё смешалось в доме Облонских.',
        'все счастливые семьи похожи друг на друга каждая несчастливая семья '
            'несчастлива по своему все смешалось в доме облонских',
      ),
      'Japanese': (
        '吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。',
        '吾輩は猫である名前はまだないどこで生まれたかとんと見当がつかぬ',
      ),
      'Chinese': (
        '人之初，性本善。性相近，習相遠。苟不教，性乃遷。教之道，貴以專。',
        '人之初性本善性相近習相遠狗不教性乃遷教之道貴以專',
      ),
      'Thai': (
        'กาลครั้งหนึ่งนานมาแล้วมีชาวนาคนหนึ่งอาศัยอยู่ในหมู่บ้านเล็กๆ '
            'ใกล้แม่น้ำสายใหญ่',
        'กาลครั้งหนึ่ง นานมาแล้ว มีชาวนาคนหนึ่ง อาศัยอยู่ในหมู่บ้านเล็กๆ '
            'ใกล้แม่น้ำสายใหญ่',
      ),
      'Arabic': (
        'كَانَ يَا مَا كَانَ فِي قَدِيمِ الزَّمَانِ مَلِكٌ عَادِلٌ يَعِيشُ فِي '
            'مَدِينَةٍ كَبِيرَةٍ عَلَى شَاطِئِ الْبَحْرِ',
        'كان يا ما كان في قديم الزمان ملك عادل يعيش في مدينة كبيرة على شاطئ '
            'البحر',
      ),
    };
    texts.forEach((language, pair) {
      test(language, () async {
        final book = ListeningBook(language, [
          chapterOf('1', [_text(1, 200), pair.$1, _text(2, 200)]),
        ]);
        expect(
          await book.find(
            _say(pair.$2, startMs: 200 * msPerWord),
            estimate: book.estimateFor(0),
          ),
          _foundAt(0, 200 + countWords(pair.$1)),
        );
      });
    });
  });

  group('front and back matter', () {
    test('blocks the index leaves out are not searched', () async {
      final licence = _text(9, 40);
      final book = ListeningBook('licence', [
        TextChapter(
          id: '1',
          title: 'Story',
          blocks: [
            ParagraphBlock([TextRun('Produced by $licence')]),
            ParagraphBlock([TextRun(_text(1, 300))]),
          ],
        ),
      ]);
      expect(book.index.chapters.single.totalWords, 300);
      final result = await book.find(_say(licence));
      expect(result, _nothing(ListeningNothingReason.notInText));
      final story = await book.find(
        _say(_filler(1, 300).sublist(40, 70).join(' ')),
      );
      expect(story, _foundAt(0, 70));
      expect((story as ListeningFound).block, 1);
    });

    test('a hit in a matter chapter has no body word', () async {
      final book = ListeningBook('preface', [
        chapterOf('1', [_text(1, 100)], title: 'Preface'),
        chapterOf('2', [_text(2, 300)], title: 'Chapter 1'),
      ]);
      final result = await book.find(
        _say(_filler(1, 100).sublist(20, 50).join(' ')),
        estimate: book.wholeBookEstimate(),
      );
      expect(result, _foundAt(0, 50));
      result as ListeningFound;
      expect(result.bodyWordOffset, isNull);
      expect(result.correctionWordFor(book.wholeBookEstimate()), isNull);
    });
  });

  group('stopping', () {
    test('a cancel from outside is seen between chapters', () async {
      var cancelled = false;
      final future = beacon.find(
        _say(_text(77, 30)),
        isCancelled: () => cancelled,
      );
      await Future<void>(() => cancelled = true);
      expect(await future, _nothing(ListeningNothingReason.cancelled));
      expect(beacon.read.length, lessThan(5));
    });

    test('a chapter that cannot be read, or is another text', () async {
      final c = longest();
      final heard = windowOf(beacon.words[c].sublist(100, 130));
      for (final content in [null, beacon.chapters[c - 1]]) {
        expect(
          await findByListening(
            heard: heard,
            index: beacon.index,
            readChapter: (_) => content,
            estimate: beacon.estimateFor(c),
          ),
          _nothing(ListeningNothingReason.textUnreadable),
        );
      }
    });

    test('an empty text', () async {
      expect(
        await findByListening(
          heard: _say(_text(1, 20)),
          index: WordIndex(converterVersion: 1, chapters: const []),
          readChapter: (_) => null,
        ),
        _nothing(ListeningNothingReason.notInText),
      );
    });
  });

  test('what was heard never shows in a text for a log', () async {
    const secret = 'zanzibar';
    final words = [secret, for (final w in beacon.words[24].take(30)) w];
    final heard = windowOf(words);
    final texts = [
      heard.toString(),
      for (final w in heard.words) w.toString(),
      for (final window in [
        heard,
        _say(secret),
        _say(List.filled(20, secret).join(' ')),
        _say('$secret ${_text(8, 25)}'),
      ])
        (await beacon.find(window)).toString(),
    ];
    for (final text in texts) {
      expect(text, isNot(contains(secret)));
      for (final w in beacon.words[24].take(30).where((w) => w.length > 5)) {
        expect(text, isNot(contains(w)));
      }
    }
    expect(heard.words.first.toString(), 'RecognisedWord(0 to 300)');
  });

  test('it runs in an isolate', () async {
    final c = longest();
    final chapters = beacon.chapters;
    final index = beacon.index;
    final heard = windowOf(beacon.words[c].sublist(300, 335));
    final result = await Isolate.run(
      () => findByListening(
        heard: heard,
        index: index,
        readChapter: (i) => chapters[i],
        estimate: buildChapterEstimate(
          index: index,
          origin: AudioChapterOrigin.metadata,
          durationMs: 600000,
          textChapter: c,
        ),
      ),
    );
    expect(result, _foundAt(c, 335));
  });

  group('time', () {
    // Text made of the fixture book's words as often as it uses them, so
    // common words are as common as in a real book, and a window of the same
    // words that is nowhere: nothing ends the search early.
    late List<String> pool;
    setUp(() => pool = [for (final c in beacon.words) ...c]);
    ListeningBook made(int chapters, int words) {
      final random = Random(5);
      return ListeningBook('made', [
        for (var c = 0; c < chapters; c++)
          chapterOf('$c', [
            for (var p = 0; p < words ~/ 100; p++)
              [for (var w = 0; w < 100; w++) pool[random.nextInt(pool.length)]]
                  .join(' '),
          ]),
      ]);
    }

    Future<Duration> best(Future<void> Function() search) async {
      var least = const Duration(days: 1);
      for (var i = 0; i < 6; i++) {
        final watch = Stopwatch()..start();
        await search();
        if (watch.elapsed < least) least = watch.elapsed;
      }
      return least;
    }

    test('the matched chapter in 20 ms', () async {
      final book = made(3, 5000);
      final heard = windowOf(
        book.words[1].sublist(2500, 2550),
        startMs: 2500 * msPerWord,
      );
      final estimate = book.estimateFor(1);
      final time = await best(() async {
        expect(await book.find(heard, estimate: estimate), _foundAt(1, 2550));
      });
      expect(book.read, [1]);
      expect(time, lessThan(budget(const Duration(milliseconds: 20))));
    });

    for (final (chapters, words) in [(40, 5000), (1, 200000)]) {
      test('200,000 words in $chapters chapter(s) in 300 ms', () async {
        final book = made(chapters, words);
        final random = Random(6);
        final heard = windowOf([
          for (var i = 0; i < 50; i++) pool[random.nextInt(pool.length)],
        ]);
        final time = await best(() async {
          expect(await book.find(heard), isNot(isA<ListeningFound>()));
        });
        expect(book.read.length, chapters);
        expect(time, lessThan(budget(const Duration(milliseconds: 300))));
      });
    }
  });
}
