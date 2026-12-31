/// Step definitions for the `chapter-matching` domain features. No
/// `@chapter-matching` scenario is `@wip` any more (TXT-302 to TXT-326); the
/// `_pending` calls only guard a step run without its Given. The golden
/// chapter lists the scenarios compare
/// against are in `../fixtures/chapter_matching/` and load through
/// `../support/chapter_matching_fixtures.dart`.
library;

import 'package:drift/drift.dart' show Value;
import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart'
    show
        addTearDown,
        equals,
        expect,
        greaterThan,
        greaterThanOrEqualTo,
        hasLength,
        isEmpty,
        isFalse,
        isNot,
        isNull,
        isTrue,
        lessThan;

import '../support/chapter_matching_fixtures.dart';
import '../support/companion_backup_device.dart';
import '../support/companion_link_world.dart';
import '../support/estimate_book_fixture.dart';
import '../support/estimate_book_index.dart';
import '../support/follow_rig.dart';
import 'registry.dart';

final class _FactsLibrary implements AudioChapterLibrary {
  _FactsLibrary(this._facts);
  final AudioBookFacts _facts;

  @override
  Future<AudioBookFacts?> read(String bookId) async => _facts;
}

Never _pending(String step) => throw UnimplementedError(step);

/// Chapter lists the matching scenarios build and the alignment they run.
const _audioKey = 'matching.audioTitles';
const _textKey = 'matching.textTitles';
const _alignmentKey = 'matching.alignment';

/// Titles unrelated to any chapter number, for "unrelated titles" scenarios.
const _unrelatedTitles = [
  'The Arrival',
  'A Cold Morning',
  'Letters Home',
  'The Quarry',
  'Under the Bridge',
  'Salt and Iron',
  'What the Tide Left',
  'The Long Table',
  'Nobody Comes',
  'A Lamp in the Window',
  'The Turning',
  'Last Light',
];

/// The titles from [first] to [last] ("Chapter 1" to "Chapter 24",
/// "CHAPTER I." to "CHAPTER XXIV.", "Track 01" to "Track 12"): the numeral in
/// [first] is replaced by every number up to the one in [last], written in the
/// same style (digits, with the same zero padding, or Roman).
List<String> _titleRange(String first, String last) {
  final digits = RegExp(r'\d+');
  final roman = RegExp(r'\b[IVXLCDM]+\b');
  final lastDigits = digits.allMatches(last).lastOrNull;
  final firstDigits = digits.allMatches(first).lastOrNull;
  if (firstDigits != null && lastDigits != null) {
    final to = int.parse(lastDigits.group(0)!);
    final width = firstDigits.group(0)!.length;
    final padded = firstDigits.group(0)!.startsWith('0');
    return [
      for (var n = 1; n <= to; n++)
        first.replaceRange(
          firstDigits.start,
          firstDigits.end,
          padded ? '$n'.padLeft(width, '0') : '$n',
        ),
    ];
  }
  final firstRoman = roman.allMatches(first).lastOrNull;
  final lastRoman = roman.allMatches(last).lastOrNull;
  if (firstRoman == null || lastRoman == null) {
    throw ArgumentError('No numeral in "$first" or "$last"');
  }
  final to = _fromRoman(lastRoman.group(0)!);
  return [
    for (var n = 1; n <= to; n++)
      first.replaceRange(firstRoman.start, firstRoman.end, _toRoman(n)),
  ];
}

int _fromRoman(String s) {
  const values = {
    'I': 1,
    'V': 5,
    'X': 10,
    'L': 50,
    'C': 100,
    'D': 500,
    'M': 1000,
  };
  var total = 0;
  for (var i = 0; i < s.length; i++) {
    final v = values[s[i]]!;
    final next = i + 1 < s.length ? values[s[i + 1]]! : 0;
    total += v < next ? -v : v;
  }
  return total;
}

String _toRoman(int n) {
  const table = [
    (1000, 'M'),
    (900, 'CM'),
    (500, 'D'),
    (400, 'CD'),
    (100, 'C'),
    (90, 'XC'),
    (50, 'L'),
    (40, 'XL'),
    (10, 'X'),
    (9, 'IX'),
    (5, 'V'),
    (4, 'IV'),
    (1, 'I'),
  ];
  final b = StringBuffer();
  var rest = n;
  for (final (value, symbol) in table) {
    while (rest >= value) {
      b.write(symbol);
      rest -= value;
    }
  }
  return b.toString();
}

/// Runs the alignment on the chapter lists the Given steps stored.
ChapterAlignment _align(ScenarioContext ctx, String step) {
  final audio = ctx.state[_audioKey] as List<String>?;
  final text = ctx.state[_textKey] as List<String>?;
  if (audio == null || text == null) _pending(step);
  final result = alignChapters(audio, text);
  ctx.state[_alignmentKey] = result;
  return result;
}

ChapterAlignment _aligned(ScenarioContext ctx, String step) {
  final result = ctx.state[_alignmentKey] as ChapterAlignment?;
  if (result == null) _pending(step);
  return result;
}

/// Registers the `chapter-matching` steps.
void registerChapterMatchingSteps(StepRegistry registry) {
  _defineWholeBookSteps(registry);
  registry
    ..define(
      'an audiobook of {int} MP3 files without chapter metadata and a {int}-chapter text',
      (ctx, args) {
        final files = args[0]! as int;
        ctx.state['audioChapterBook'] = AudioBookFacts(
          title: 'Twelve files',
          files: [
            for (var i = 0; i < files; i++)
              AudioFileFacts(
                index: i,
                name: 'file${(i + 1).toString().padLeft(2, '0')}.mp3',
                duration: Duration(minutes: 10, seconds: i + 1),
              ),
          ],
        );
        ctx.state['audioChapterTextCount'] = args[1]! as int;
      },
    )
    ..define('the text is linked', (ctx, args) async {
      final facts = ctx.state['audioChapterBook'] as AudioBookFacts?;
      if (facts == null) {
        _align(ctx, 'the text is linked');
        return;
      }
      ctx.state['audioChapterList'] = await AudioChapterSource(
        _FactsLibrary(facts),
      ).chaptersOf('book');
    })
    ..define('files are treated as chapters and matched in order', (ctx, args) {
      final list = ctx.state['audioChapterList'] as AudioChapterList?;
      if (list == null) {
        return _pending('files are treated as chapters and matched in order');
      }
      final texts = ctx.state['audioChapterTextCount']! as int;
      expect(list.origin, AudioChapterOrigin.files);
      // Synthetic titles are what makes the later stages match by order.
      expect(list.titlesSynthetic, isTrue);
      expect(list.chapters, hasLength(texts));
      expect(
        [for (final c in list.chapters) c.index],
        [for (var i = 0; i < texts; i++) i],
      );
      // Real alignment: the files' synthetic titles against a text of
      // numbered chapters match one to one, in order.
      final result = alignChapters(
        [for (final c in list.chapters) c.title],
        [for (var n = 1; n <= texts; n++) 'CHAPTER ${_toRoman(n)}.'],
      );
      for (var i = 0; i < texts; i++) {
        expect(result.textFor(i), i, reason: 'file ${i + 1}');
      }
      expect(result.summary.orderOnly, isTrue);
    })
    ..define(
      'audio chapters {string} to {string} and text chapters {string} to {string}',
      (ctx, args) {
        ctx.state[_audioKey] = _titleRange(
          args[0]! as String,
          args[1]! as String,
        );
        ctx.state[_textKey] = _titleRange(
          args[2]! as String,
          args[3]! as String,
        );
      },
    )
    ..define(
      'each audio chapter is matched to the text chapter with the same number',
      (ctx, args) {
        final result = _aligned(
          ctx,
          'each audio chapter is matched to the text chapter with the same number',
        );
        expect(result.audioCount, result.textCount);
        for (var i = 0; i < result.audioCount; i++) {
          expect(result.textFor(i), i, reason: 'audio chapter ${i + 1}');
        }
        expect(result.summary.toCheck, 0);
      },
    )
    ..define(
      'audio chapters titled {string} to {string} and {int} text chapters with unrelated titles',
      (ctx, args) {
        final count = args[2]! as int;
        ctx.state[_audioKey] = _titleRange(
          args[0]! as String,
          args[1]! as String,
        );
        ctx.state[_textKey] = [
          for (var i = 0; i < count; i++)
            i < _unrelatedTitles.length
                ? _unrelatedTitles[i]
                : '${_unrelatedTitles[i % _unrelatedTitles.length]} ${i ~/ _unrelatedTitles.length + 1}',
        ];
      },
    )
    ..define(
      'chapters are matched in order and the summary notes that matching used order only',
      (ctx, args) {
        final result = _aligned(
          ctx,
          'chapters are matched in order and the summary notes that matching used order only',
        );
        expect(result.audioCount, result.textCount);
        for (var i = 0; i < result.audioCount; i++) {
          expect(result.textFor(i), i, reason: 'audio chapter ${i + 1}');
        }
        expect(result.summary.orderOnly, isTrue);
      },
    )
    ..define('audio chapter {string} and text chapter {string}', (ctx, args) {
      ctx.state[_audioKey] = [args[0]! as String];
      ctx.state[_textKey] = [args[1]! as String];
    })
    ..define('matching runs', (ctx, args) {
      _align(ctx, 'matching runs');
    })
    ..define('they are matched', (ctx, args) {
      final result = _aligned(ctx, 'they are matched');
      expect(result.pairs.length, 1);
      expect(result.textFor(0), 0);
    })
    ..define('matching runs twice on the same inputs', (ctx, args) {
      final audio = [
        'Opening credits',
        for (var n = 1; n <= 20; n++) 'Chapter $n',
        'End credits',
      ];
      final text = [
        'Title page',
        for (var n = 1; n <= 20; n++) 'CHAPTER ${_toRoman(n)}.',
        'Project Gutenberg License',
      ];
      // Fresh list objects the second time: identity must not matter.
      ctx.state['matching.first'] = alignChapters(audio, text);
      ctx.state['matching.second'] = alignChapters(
        List.of(audio),
        List.of(text),
      );
    })
    ..define('the results are identical', (ctx, args) {
      final a = ctx.state['matching.first'] as ChapterAlignment?;
      final b = ctx.state['matching.second'] as ChapterAlignment?;
      if (a == null || b == null) _pending('the results are identical');
      expect(b, equals(a));
      expect(b.hashCode, a.hashCode);
      expect(b.summary.text, a.summary.text);
    })
    ..define(
      'a Gutenberg text with a header, {int} chapters and a licence section, and an audiobook with {int} chapters plus {string}',
      (ctx, args) {
        final chapters = args[0]! as int;
        ctx.state[_audioKey] = [
          args[2]! as String,
          for (var n = 1; n <= (args[1]! as int); n++) 'Chapter $n',
        ];
        ctx.state[_textKey] = [
          'Project Gutenberg header',
          for (var n = 1; n <= chapters; n++) 'CHAPTER ${_toRoman(n)}.',
          'Project Gutenberg licence',
        ];
      },
    )
    ..define(
      'the {int} audio chapters match the {int} text chapters and the opening credits and licence stay unmatched',
      (ctx, args) {
        const step =
            'the {int} audio chapters match the {int} text chapters and the opening credits and licence stay unmatched';
        final result = _aligned(ctx, step);
        final count = args[0]! as int;
        expect(args[1], count);
        expect(result.textFor(0), isNull, reason: 'opening credits');
        for (var n = 1; n <= count; n++) {
          expect(result.textFor(n), n, reason: 'audio chapter $n');
        }
        expect(result.unmatchedText, equals([0, count + 1]));
        expect(result.summary.toCheck, 0);
      },
    )
    ..define(
      'the audiobook has a chapter {string} and the text has a chapter {string}',
      (ctx, args) {
        ctx.state[_audioKey] = [args[0]! as String];
        ctx.state[_textKey] = [args[1]! as String];
      },
    )
    ..define('those two are matched by title', (ctx, args) {
      final result = _aligned(ctx, 'those two are matched by title');
      expect(result.pairs.length, 1);
      expect(result.textFor(0), 0);
      expect(result.orderOnly, isFalse);
      expect(result.pairs.single.confidence, kExactTitleScore);
    })
    ..define(
      'the user scrolls within text chapter {int} while audio is in chapter {int}',
      (ctx, args) {
        final rig = FollowRig.of(ctx)..openAt(args[1]! as int);
        rig.markNow();
        rig.controller.readerScrolled(args[0]! as int, byUser: true);
        ctx.state['follow.scrolledTo'] = args[0];
      },
    )
    ..define(
      'following stops, the text stays where the user scrolled and the indicator is shown as off',
      (ctx, args) {
        final rig = FollowRig.of(ctx);
        final state = rig.controller.state;
        expect(state.mode, FollowMode.free);
        expect(rig.fresh, isEmpty);
        expect(state.readerChapter, ctx.state['follow.scrolledTo']);
        expect(state.indicator.on, isFalse);
        expect(state.indicator.enabled, isTrue);
        expect(state.indicator.label, kEstimatedPositionLabel);
      },
    )
    ..define('the reader is not following', (ctx, args) {
      final rig = FollowRig.of(ctx)..openAt(4);
      rig.controller.readerScrolled(4, byUser: true);
      expect(rig.controller.state.mode, FollowMode.free);
    })
    ..define('audio enters chapter {int}', (ctx, args) {
      final rig = FollowRig.of(ctx);
      if (rig.controller.state.audioChapter == null) rig.openAt(4);
      rig.markNow();
      rig.controller.audioChapterChanged(args[0]! as int);
    })
    ..define('the reader does not move', (ctx, args) {
      final rig = FollowRig.of(ctx);
      expect(rig.fresh, isEmpty);
    })
    ..define('the user corrected chapter {int}', (ctx, args) async {
      final rig = await _MatchRig.start(ctx);
      final chapter = args[0]! as int;
      // The fixture's manual row: audio 5 matched to text chapter 6.
      await rig.matcher.setTextChapter(_MatchRig.book, chapter - 1, chapter);
      rig.corrected = chapter - 1;
    })
    ..define(
      'the book\'s chapter list is re-read with the same {int} chapters',
      (ctx, args) async {
        final rig = _MatchRig.of(ctx);
        expect(rig.audio.titles, hasLength(args[0]! as int));
        rig.audio.titles = [...rig.audio.titles];
        rig.result = await rig.matcher.ensure(_MatchRig.book);
      },
    )
    ..define('the correction remains', (ctx, args) {
      final rig = _MatchRig.of(ctx);
      final row = rig.result!.snapshot!.rows[rig.corrected];
      expect(row.manual, isTrue);
      expect(row.text, rig.corrected + 1);
      expect(rig.result!.dropped, isEmpty);
    })
    ..define(
      'a manually matched text chapter no longer exists after a text replacement',
      (ctx, args) async {
        final rig = await _MatchRig.start(ctx);
        final f = loadChapterMatchingFixture('manual-rows-survive');
        final manual = (f['manual']! as List).single as Map;
        final audio = (manual['audio']! as int) - 1;
        final text = (manual['text']! as int) - 1;
        await rig.matcher.setTextChapter(_MatchRig.book, audio, text);
        final removed =
            ((f['afterTextReplaced']! as Map)['removedTextChapter']! as int) -
            1;
        expect(removed, text);
        rig.texts.titles = [...rig.texts.titles]..removeAt(removed);
        rig.corrected = audio;
        rig.result = await rig.matcher.ensure(_MatchRig.book);
      },
    )
    ..define(
      'its row is cleared and a notice states how many manual matches were dropped',
      (ctx, args) {
        final rig = _MatchRig.of(ctx);
        final f = loadChapterMatchingFixture('manual-rows-survive');
        final expected = (f['afterTextReplaced']! as Map)['notice'];
        expect(rig.result!.droppedNotice, expected);
        expect(rig.result!.droppedCount, 1);
        final row = rig.result!.snapshot!.rows[rig.corrected];
        expect(row.manual, isFalse);
        expect(rig.result!.snapshot!.rows.where((r) => r.manual), isEmpty);
      },
    )
    // Matching is a pure function of two title lists: nothing is passed in
    // that could reach a network or a plugin. golden_test.dart also scans the
    // matching library's imports. "Airplane mode" therefore means: no service
    // is registered at all.
    ..define('airplane mode', (ctx, args) {
      ctx.state['matching.offline'] = true;
    })
    ..define('a text is linked from the device', (ctx, args) {
      expect(ctx.state['matching.offline'], isTrue);
      ctx.state[_alignmentKey] = alignChapters(
        ['Opening credits', for (var n = 1; n <= 12; n++) 'Chapter $n'],
        ['Title page', for (var n = 1; n <= 12; n++) 'CHAPTER ${_toRoman(n)}.'],
      );
    })
    ..define('matching completes and the summary is shown', (ctx, args) {
      final result = _aligned(
        ctx,
        'matching completes and the summary is shown',
      );
      expect(result.summary.text, '12 of 13 audio chapters matched');
    })
    ..define('{int} audio chapters are matched against {int} text chapters', (
      ctx,
      args,
    ) {
      final audio = [for (var n = 1; n <= (args[0]! as int); n++) 'Chapter $n'];
      final text = [
        for (var n = 1; n <= (args[1]! as int); n++) 'CHAPTER ${_toRoman(n)}.',
      ];
      final watch = Stopwatch()..start();
      final result = alignChapters(audio, text);
      watch.stop();
      ctx.state[_alignmentKey] = result;
      ctx.state['matching.elapsed'] = watch.elapsed;
    })
    ..define('matching completes within {int} second in the performance test', (
      ctx,
      args,
    ) {
      // The timing is asserted in test/companion/matching/golden_test.dart
      // (warm-up, median of five, strict when run alone). Here: the run
      // finished with every chapter matched, within a loose bound.
      final result = _aligned(ctx, 'matching completes within {int} second');
      expect(result.summary.matched, 500);
      expect(
        ctx.state['matching.elapsed'] as Duration,
        lessThan(budget(Duration(seconds: 10 * (args[0]! as int)))),
      );
    })
    ..define('playback is in chapter {int} and the reader is following', (
      ctx,
      args,
    ) {
      final rig = FollowRig.of(ctx);
      rig.controller.audioChapterChanged(args[0]! as int);
      expect(rig.controller.state.following, isTrue);
      expect(rig.controller.state.textOpen, isFalse);
    })
    ..define(
      'it shows the estimated paragraph of text chapter {int} (its start when no estimate exists), unless a reading position was saved while the user was last reading in that same chapter and following was not active',
      (ctx, args) {
        final chapter = args[0]! as int;
        final rig = FollowRig.of(ctx);
        expect(rig.fresh, hasLength(1));
        final jump = rig.fresh.single;
        expect(jump.textChapter, chapter);
        expect(jump.toEstimate, isTrue);
        expect(jump.reason, FollowJumpReason.openEstimate);
        expect(rig.controller.state.following, isTrue);
        // The exception: a place saved in that chapter while reading by hand
        // wins; saved while following, or in another chapter, does not.
        FollowJump opened(TextFollowLocation saved, {required bool free}) {
          final other = FollowRig()..controller.audioChapterChanged(chapter);
          other.controller.textOpened(saved: saved, savedWhileFree: free);
          return other.jumps.single;
        }

        final here = TextFollowLocation(chapterIndex: chapter, blockIndex: 6);
        final wins = opened(here, free: true);
        expect(wins.reason, FollowJumpReason.openSaved);
        expect(wins.savedLocation, here);
        expect(opened(here, free: false).toEstimate, isTrue);
        final elsewhere = TextFollowLocation(chapterIndex: chapter + 1);
        expect(opened(elsewhere, free: true).toEstimate, isTrue);
      },
    )
    ..define('the user seeks to another audio chapter', (ctx, args) {
      // Pause is the audio engine's business: the controller only ever sees
      // the chapter index, so a paused seek is the same input.
      final rig = FollowRig.of(ctx);
      if (rig.controller.state.audioChapter == null) rig.openAt(4);
      rig.markNow();
      rig.controller.audioChapterChanged(8);
    })
    ..define('the reader follows to the matched chapter', (ctx, args) {
      final rig = FollowRig.of(ctx);
      expect(rig.fresh, hasLength(1));
      expect(rig.fresh.single.textChapter, 8);
      expect(rig.controller.state.following, isTrue);
    })
    ..define('the user switches to Cover and then back to Text', (ctx, args) {
      final rig = FollowRig.of(ctx);
      rig.markNow();
      rig.controller.textClosed();
      rig.controller.textOpened();
    })
    ..define('the reader shows the estimated paragraph and following is on', (
      ctx,
      args,
    ) {
      final rig = FollowRig.of(ctx);
      final state = rig.controller.state;
      expect(state.following, isTrue);
      expect(state.indicator.on, isTrue);
      expect(rig.fresh, hasLength(1));
      final jump = rig.fresh.single;
      expect(jump.toEstimate, isTrue);
      expect(jump.reason, FollowJumpReason.tabReturn);
      expect(jump.textChapter, state.targetTextChapter);
    })
    ..define('the reader is following in chapter {int}', (ctx, args) {
      final rig = FollowRig.of(ctx)..openAt(args[0]! as int);
      expect(rig.controller.state.following, isTrue);
      expect(rig.controller.state.readerChapter, args[0]);
    })
    ..define('playback enters an unmatched audio chapter', (ctx, args) {
      final rig = FollowRig.of(ctx)..markNow();
      rig.controller.audioChapterChanged(unmatchedAudio);
    })
    ..define('the reader keeps showing chapter {int} and shows the note', (
      ctx,
      args,
    ) {
      final rig = FollowRig.of(ctx);
      final state = rig.controller.state;
      expect(rig.fresh, isEmpty);
      expect(state.following, isTrue);
      expect(state.readerChapter, args[0]);
      expect(state.note, kFollowNoMatchNote);
    });
}

final class _RigAudio implements AudioChapterLibrary {
  List<String> titles = [];

  @override
  Future<AudioBookFacts?> read(String bookId) async => AudioBookFacts(
    title: 'Book',
    files: [
      AudioFileFacts(
        index: 0,
        name: 'a.mp3',
        duration: Duration(seconds: titles.length),
      ),
    ],
    chapters: [
      for (var i = 0; i < titles.length; i++)
        PlayableChapter(
          index: i,
          title: titles[i],
          start: Duration(seconds: i),
          end: Duration(seconds: i + 1),
        ),
    ],
  );
}

final class _RigTexts implements TextChapterTitles {
  List<String> titles = [];

  @override
  Future<List<String>?> titlesOf(String textId) async => titles;
}

/// A book whose chapters and text come from the `manual-rows-survive`
/// fixture, matched by a real [ChapterMatcher] over an in-memory database.
final class _MatchRig {
  _MatchRig(this.world, this.audio, this.texts, this.matcher);

  static const _key = 'matching.rig';
  static const book = 'book-rig';

  final CompanionLinkWorld world;
  final _RigAudio audio;
  final _RigTexts texts;
  final ChapterMatcher matcher;
  int corrected = -1;
  MatchResult? result;

  static _MatchRig of(ScenarioContext ctx) {
    final rig = ctx.state[_key] as _MatchRig?;
    if (rig == null) _pending('a matched book');
    return rig;
  }

  static Future<_MatchRig> start(ScenarioContext ctx) async {
    final existing = ctx.state[_key] as _MatchRig?;
    if (existing != null) return existing;
    final world = CompanionLinkWorld.create();
    addTearDown(world.dispose);
    final f = loadChapterMatchingFixture('manual-rows-survive');
    List<String> titles(String k) => [
      for (final c in f[k]! as List) (c! as Map)['title']! as String,
    ];
    final audio = _RigAudio()..titles = titles('audio');
    final texts = _RigTexts()..titles = titles('text');
    await world.addBook('Rig');
    await world.db
        .into(world.db.companionTexts)
        .insert(
          CompanionTextsCompanion.insert(
            id: 'rig-text',
            bookId: const Value(book),
            format: 'epub',
            title: 'T',
            sourceKind: 'device',
            size: 1,
            sha256: 'x',
            convertedVersion: 1,
            importedAt: DateTime.utc(2026, 1, 1),
          ),
        );
    final matcher = ChapterMatcher(
      database: world.db,
      audio: AudioChapterSource(audio),
      texts: texts,
    );
    await matcher.ensure(book);
    final rig = _MatchRig(world, audio, texts, matcher);
    ctx.state[_key] = rig;
    return rig;
  }
}

// ---------------------------------------------------------------------------
// The whole-book estimate (task 3.19)
// ---------------------------------------------------------------------------

/// A one-file audiobook without chapters, linked to a text: a real library
/// database and link row, the fixture book's word index, a ten hour audio.
final class _WholeBookWorld {
  _WholeBookWorld(this.device) : index = estimateBookIndex(_manifest());

  static Map<String, Object?> _manifest() => loadEstimateBookManifest();

  final CompanionBackupDevice device;
  final WordIndex index;
  static const durationMs = 10 * 3600 * 1000;
  late final flag = WholeBookEstimateStore(device.db);
  late final points = CorrectionPointStore(device.db);

  Future<ChapterEstimate> estimate([ChapterEstimateSource? source]) =>
      (source ?? ChapterEstimateSource(device.db)).estimate(
        bookId: 'x',
        audioChapter: 0,
        index: index,
        origin: AudioChapterOrigin.wholeBook,
        durationMs: durationMs,
        textChapter: null,
      );

  int? farOffMs;
  int? tappedChapter;
  int? tappedBlock;
}

Future<_WholeBookWorld> _wholeBook(ScenarioContext ctx) async {
  final existing = ctx.state['wholeBook.world'] as _WholeBookWorld?;
  if (existing != null) return existing;
  final device = CompanionBackupDevice();
  addTearDown(device.close);
  await device.book('x');
  await device.link('x');
  return ctx.state['wholeBook.world'] = _WholeBookWorld(device);
}

void _defineWholeBookSteps(StepRegistry registry) {
  registry
    ..define('a one-file audiobook without chapters and a linked text', (
      ctx,
      args,
    ) async {
      final w = await _wholeBook(ctx);
      // Off by default, with no estimated place and no scroll.
      expect(await w.flag.isOn('x'), isFalse);
      final e = await w.estimate();
      expect(e.kind, EstimateKind.none);
      expect(e.reason, NoEstimateReason.wholeBookOff);
    })
    ..define('the user turns on {string}', (ctx, args) async {
      final w = await _wholeBook(ctx);
      expect(args[0], 'Estimate position over the whole book (rough)');
      expect(await w.flag.set('x', on: true), isTrue);
    })
    ..define('the reader follows by whole-book word proportion with an estimated place, and '
        'the choice is still on after restart', (ctx, args) async {
      final w = await _wholeBook(ctx);
      // A restart: a second connection to the same database file.
      final reopened = w.device.reopenDatabase();
      addTearDown(reopened.close);
      expect(await WholeBookEstimateStore(reopened).isOn('x'), isTrue);
      final e = await w.estimate(ChapterEstimateSource(reopened));
      expect(e.kind, EstimateKind.wholeBook);
      final body = w.index.bodyWords;
      for (final ms in [0, 1, 3600000, 18000000, 35999999, 36000000]) {
        final word = proportionalWord(ms, _WholeBookWorld.durationMs, body);
        final at = e.at(ms)!;
        expect(at.word, word, reason: 'at $ms');
        final where = w.index.locateBodyWord(word)!;
        expect((at.chapter, at.block), (where.chapter, where.block));
      }
    })
    ..define('the whole-book estimate is on', (ctx, args) async {
      final w = await _wholeBook(ctx);
      await w.flag.set('x', on: true);
      // The listener has already corrected the estimate once.
      final e = await w.estimate();
      final word = e.firstWordOfBlock(2, 0);
      expect(word, greaterThan(0));
      final out = await w.points.add(
        bookId: 'x',
        audioChapter: 0,
        audioMs: 3600000,
        word: word,
        chapter: BodyWordSpace(w.index),
        durationMs: _WholeBookWorld.durationMs,
      );
      expect(out.status, CorrectionStatus.stored);
    })
    ..define(
      'a one-file audiobook without chapters whose stored match list is one row '
      'without a text chapter, and the whole-book estimate is on',
      (ctx, args) async {
        final w = await _wholeBook(ctx);
        await w.device.db
            .into(w.device.db.textChapterMatches)
            .insert(
              TextChapterMatchesCompanion.insert(
                bookId: 'x',
                audioChapterIndex: 0,
                origin: 'auto',
                confidence: 0,
              ),
            );
        await w.flag.set('x', on: true);
      },
    )
    ..define('the reader shows the position button', (ctx, args) async {
      final w = await _wholeBook(ctx);
      final rows = (await ChapterMatchStore(w.device.db).read('x'))!.rows;
      expect(rows.single.text, isNull);
      ctx.state['wholeBook.follow'] = TextFollowController()
        ..bookChanged('x')
        ..matchesChanged(FollowMatches.fromRows(rows))
        ..audioChapterChanged(0)
        ..textOpened();
      ctx.state['wholeBook.estimate'] = await w.estimate();
    })
    ..define(
      'the button is enabled and says {string}, can turn following off and on, '
      'and shows no {string} note; with the switch off, or for a chapter '
      'without a match in a book with chapters, it says there is no matching '
      'text as before',
      (ctx, args) async {
        final c = ctx.state['wholeBook.follow'] as TextFollowController;
        final estimate = ctx.state['wholeBook.estimate'] as ChapterEstimate;
        // Without an estimate (the switch off) it says there is no text.
        expect(c.state.indicator.enabled, isFalse);
        expect(c.state.indicator.label, kFollowNoMatchLabel);
        c.estimateAvailable(estimate.hasEstimate);
        expect(c.state.indicator.enabled, isTrue);
        expect(c.state.indicator.label, args[0]);
        expect(c.state.indicator.on, isTrue);
        expect(c.state.note, isNull);
        c.indicatorTapped();
        expect(c.state.indicator.on, isFalse);
        c.indicatorTapped();
        expect(c.state.indicator.on, isTrue);
        // The switch turned off: the estimate goes and the button says so.
        c.estimateAvailable(false);
        expect(c.state.indicator.enabled, isFalse);
        expect(c.state.note, kFollowNoMatchNote);
        // A book with chapters where one has no match: no estimate, no change.
        final other = TextFollowController()
          ..bookChanged('y')
          ..matchesChanged(const FollowMatches([0, null]))
          ..audioChapterChanged(1)
          ..textOpened();
        expect(other.state.indicator.enabled, isFalse);
        expect(other.state.indicator.label, kFollowNoMatchLabel);
      },
    )
    ..define('the user turns it off', (ctx, args) async {
      final w = await _wholeBook(ctx);
      expect(await w.flag.set('x', on: false), isTrue);
    })
    ..define('the estimated place and auto-scroll stop and stored correction points are kept '
        'for later', (ctx, args) async {
      final w = await _wholeBook(ctx);
      final e = await w.estimate();
      expect(e.kind, EstimateKind.none);
      expect(e.hasEstimate, isFalse);
      expect(e.at(3600000), isNull);
      expect(await w.points.pointsFor('x', 0), hasLength(1));
      // Turning it on again finds the point where it was.
      await w.flag.set('x', on: true);
      final back = await w.estimate();
      expect(back.at(3600000)!.chapter, 2);
      expect(back.at(3600000)!.block, 0);
    })
    ..define(
      'a one-file audiobook without chapters with the whole-book estimate on '
      'and far off',
      (ctx, args) async {
        final w = await _wholeBook(ctx);
        await w.flag.set('x', on: true);
        final e = await w.estimate();
        w.farOffMs = 2 * 3600000;
        // The narrator is at chapter 4's second paragraph (list position 3); the estimate has
        // the audio somewhere else entirely.
        w.tappedChapter = 3;
        w.tappedBlock = 1;
        final off = e.at(w.farOffMs!)!;
        expect((
          off.chapter,
          off.block,
        ), isNot((w.tappedChapter, w.tappedBlock)));
      },
    )
    ..define('the user taps a paragraph and chooses {string}', (
      ctx,
      args,
    ) async {
      final w = await _wholeBook(ctx);
      expect(args[0], "I'm hearing this");
      final e = await w.estimate();
      final word = e.firstWordOfBlock(w.tappedChapter!, w.tappedBlock!);
      expect(word, greaterThan(0));
      final out = await w.points.add(
        bookId: 'x',
        audioChapter: 0,
        audioMs: w.farOffMs!,
        word: word,
        chapter: BodyWordSpace(w.index),
        durationMs: _WholeBookWorld.durationMs,
      );
      expect(out.status, CorrectionStatus.stored);
    })
    ..define('the estimate interpolates through that correction point', (
      ctx,
      args,
    ) async {
      final w = await _wholeBook(ctx);
      final e = await w.estimate();
      expect(e.kind, EstimateKind.wholeBook);
      expect(e.points, 1);
      final at = e.at(w.farOffMs!)!;
      expect((at.chapter, at.block), (w.tappedChapter, w.tappedBlock));
      // Later audio interpolates from there to the end of the body.
      final end = e.at(_WholeBookWorld.durationMs)!;
      expect(end.word, w.index.bodyWords);
      var last = 0;
      for (var ms = 0; ms <= _WholeBookWorld.durationMs; ms += 600000) {
        final word = e.at(ms)!.word;
        expect(word, greaterThanOrEqualTo(last));
        last = word;
      }
    });
}
