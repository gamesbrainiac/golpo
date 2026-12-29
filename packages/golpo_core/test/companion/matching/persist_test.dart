// Tests of chapter-match persistence and re-matching (add-companion-texts
// task 3.7): round trip, cheap ensure, every re-match trigger, manual rows
// kept and dropped, manual edits, reset, concurrency, the link lifecycle.
@Timeout(Duration(seconds: 30))
library;

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../../support/chapter_matching_fixtures.dart';
import '../../support/companion_link_world.dart';
import '../../support/delete_test_world.dart' show RecordingBookLauncher;

/// The audio side the matcher reads, changed by the tests.
final class _Audio implements AudioChapterLibrary {
  List<String> titles = [];
  bool metadata = true;
  bool exists = true;

  @override
  Future<AudioBookFacts?> read(String bookId) async {
    if (!exists) return null;
    final n = titles.length;
    return AudioBookFacts(
      title: 'Book',
      files: [
        AudioFileFacts(
          index: 0,
          name: 'a.mp3',
          duration: Duration(milliseconds: n * 1000),
        ),
      ],
      chapters: metadata
          ? [
              for (var i = 0; i < n; i++)
                PlayableChapter(
                  index: i,
                  title: titles[i],
                  start: Duration(milliseconds: i * 1000),
                  end: Duration(milliseconds: (i + 1) * 1000),
                ),
            ]
          : const [],
    );
  }
}

/// The text side: titles per text id.
final class _Texts implements TextChapterTitles {
  final Map<String, List<String>> titles = {};

  /// Titles of every text id not in [titles] (ids made by a real link).
  List<String>? anyText;

  @override
  Future<List<String>?> titlesOf(String textId) async =>
      titles[textId] ?? anyText;
}

List<String> _chapters(int n) => [for (var i = 1; i <= n; i++) 'Chapter $i'];

late CompanionLinkWorld _w;
late _Audio _audio;
late _Texts _texts;
late ChapterMatcher _matcher;
late int _aligns;

ChapterAlignment _counting(
  List<String> a,
  List<String> t, {
  bool singleFileWithoutChapters = false,
  Map<int, int?> fixed = const {},
}) {
  _aligns++;
  return alignChapters(
    a,
    t,
    singleFileWithoutChapters: singleFileWithoutChapters,
    fixed: fixed,
  );
}

ChapterMatcher _newMatcher() => ChapterMatcher(
  database: _w.db,
  audio: AudioChapterSource(_audio),
  texts: _texts,
  align: _counting,
);

const _book = 'book-dracula';
const _text = 'text-1';

/// A linked text row without files (matching reads titles from [_texts]).
Future<void> _insertText(String id, {String? bookId = _book}) => _w.db
    .into(_w.db.companionTexts)
    .insert(
      CompanionTextsCompanion.insert(
        id: id,
        bookId: Value(bookId),
        format: 'epub',
        title: 'T',
        sourceKind: 'device',
        size: 1,
        sha256: 'x',
        convertedVersion: 1,
        importedAt: DateTime.utc(2026, 1, 1),
      ),
    );

Future<void> _setUpBook(List<String> audio, List<String> text) async {
  await _w.addBook('Dracula');
  _audio.titles = audio;
  _texts.titles[_text] = text;
  await _insertText(_text);
}

List<int?> _texts_(MatchSnapshot s) => [for (final r in s.rows) r.text];

void main() {
  setUp(() {
    _w = CompanionLinkWorld.create();
    _audio = _Audio();
    _texts = _Texts();
    _aligns = 0;
    _matcher = _newMatcher();
  });
  tearDown(() => _w.dispose());

  group('round trip and cheap ensure', () {
    test('computes, stores one row per audio chapter, reads back', () async {
      await _setUpBook(_chapters(24), _chapters(24));

      final r = await _matcher.ensure(_book);

      expect(r.status, MatchStatus.computed);
      expect(r.snapshot!.summary.text, '24 of 24 audio chapters matched');
      final again = await _newMatcher().snapshot(_book);
      expect(again!.rows, r.snapshot!.rows);
      expect(again.rows.map((x) => x.text), [for (var i = 0; i < 24; i++) i]);
      expect(again.rows.every((x) => !x.manual && !x.uncertain), isTrue);
      expect(again.stored.meta!.textId, _text);
      expect(again.unmatchedText, isEmpty);
    });

    test('stores the flags and uncertain rows', () async {
      await _setUpBook(
        ['Track 01', 'Track 02', 'Track 03'],
        ['The Arrival', 'A Cold Morning', 'Letters Home'],
      );
      final r = await _matcher.ensure(_book);
      expect(r.snapshot!.summary.orderOnly, isTrue);
      expect(r.snapshot!.stored.meta!.orderOnly, isTrue);
      expect(r.snapshot!.summary.matched, 3);
      expect(r.snapshot!.summary.toCheck, 0);
      final back = await _newMatcher().snapshot(_book);
      expect(back!.summary.text, '3 of 3 audio chapters matched');
      expect(back.summary.orderOnly, isTrue);
    });

    test('a second ensure runs no alignment, nor does a new matcher', () async {
      await _setUpBook(_chapters(24), _chapters(24));
      await _matcher.ensure(_book);
      expect(_aligns, 1);

      final again = await _matcher.ensure(_book);
      final fresh = await _newMatcher().ensure(_book);

      expect(again.status, MatchStatus.unchanged);
      expect(fresh.status, MatchStatus.unchanged);
      expect(_aligns, 1);
    });

    test('titles that normalise alike do not re-match', () async {
      await _setUpBook(_chapters(5), _chapters(5));
      await _matcher.ensure(_book);
      _audio.titles = [for (var i = 1; i <= 5; i++) 'CHAPTER $i.'];
      _texts.titles[_text] = [
        'I',
        'II',
        'III',
        'IV',
        'V',
      ].map((r) => 'Chapter $r').toList();

      expect((await _matcher.ensure(_book)).status, MatchStatus.unchanged);
      expect(_aligns, 1);
    });

    test('nothing is computed without a link, audio or text', () async {
      await _w.addBook('Dracula');
      _audio.titles = _chapters(3);
      expect((await _matcher.ensure(_book)).status, MatchStatus.noText);
      await _insertText(_text);
      expect(
        (await _matcher.ensure(_book)).status,
        MatchStatus.textUnavailable,
      );
      _texts.titles[_text] = _chapters(3);
      _audio.exists = false;
      expect(
        (await _matcher.ensure(_book)).status,
        MatchStatus.noAudioChapters,
      );
      expect(await _newMatcher().snapshot(_book), isNull);
      expect(_aligns, 0);
    });

    test(
      'a one-file audiobook without chapters gets one unmatched row',
      () async {
        await _setUpBook(_chapters(1), _chapters(27));
        _audio.metadata = false;
        final r = await _matcher.ensure(_book);
        expect(r.snapshot!.noChapters, isTrue);
        expect(r.snapshot!.rows.single.text, isNull);
        expect(r.snapshot!.summary.matched, 0);
        expect(r.snapshot!.unmatchedText, hasLength(27));
      },
    );
  });

  group('re-match triggers', () {
    test('the text got different chapters', () async {
      await _setUpBook(_chapters(5), _chapters(5));
      await _matcher.ensure(_book);
      _texts.titles[_text] = ['Preface', ..._chapters(5)];

      final r = await _matcher.ensure(_book);

      expect(r.status, MatchStatus.rematched);
      expect(_texts_(r.snapshot!), [1, 2, 3, 4, 5]);
      expect(_aligns, 2);
    });

    test('the audiobook chapters changed', () async {
      await _setUpBook(_chapters(5), _chapters(5));
      await _matcher.ensure(_book);
      _audio.titles = ['Opening Credits', ..._chapters(5)];

      final r = await _matcher.ensure(_book);

      expect(r.status, MatchStatus.rematched);
      expect(_texts_(r.snapshot!), [null, 0, 1, 2, 3, 4]);
    });

    test('a different algorithm version in the stored fingerprint', () async {
      await _setUpBook(_chapters(5), _chapters(5));
      await _matcher.ensure(_book);
      final key = matchMetaKey(_book);
      final row = await (_w.db.select(
        _w.db.settings,
      )..where((t) => t.key.equals(key))).getSingle();
      await _w.db
          .update(_w.db.settings)
          .write(
            SettingsCompanion(
              value: Value(
                row.value.replaceFirst(
                  RegExp(r'"fp":"[0-9a-f]+"'),
                  '"fp":"older-version"',
                ),
              ),
            ),
          );

      expect((await _matcher.ensure(_book)).status, MatchStatus.rematched);
      expect((await _matcher.ensure(_book)).status, MatchStatus.unchanged);
    });

    test('rows without details (a restored backup) are recomputed', () async {
      await _setUpBook(_chapters(5), _chapters(5));
      await _w.db
          .into(_w.db.textChapterMatches)
          .insert(
            TextChapterMatchesCompanion.insert(
              bookId: _book,
              audioChapterIndex: 1,
              textChapterIndex: const Value(3),
              origin: 'manual',
              confidence: 1,
            ),
          );

      final r = await _matcher.ensure(_book);

      expect(r.status, MatchStatus.rematched);
      expect(r.snapshot!.rows[1].text, 3);
      expect(r.snapshot!.rows[1].manual, isTrue);
      expect(r.dropped, isEmpty);
    });

    test('the fingerprint changes with the algorithm version constant', () {
      final a = matchFingerprint(
        audioTitles: ['Chapter 1'],
        textTitles: ['Chapter 1'],
        noChapters: false,
      );
      expect(kAlignAlgorithmVersion, greaterThanOrEqualTo(1));
      expect(
        a,
        isNot(
          matchFingerprint(
            audioTitles: ['Chapter 1'],
            textTitles: ['Chapter 2'],
            noChapters: false,
          ),
        ),
      );
      expect(
        a,
        isNot(
          matchFingerprint(
            audioTitles: ['Chapter 1'],
            textTitles: ['Chapter 1'],
            noChapters: true,
          ),
        ),
      );
    });
  });

  group('manual rows', () {
    test('kept when the same chapters are read again', () async {
      await _setUpBook(_chapters(24), _chapters(24));
      await _matcher.ensure(_book);
      await _matcher.setTextChapter(_book, 4, 5);
      _audio.titles = _chapters(24);
      _audio.titles[10] = 'Chapter 11 (renamed)';

      final r = await _matcher.ensure(_book);

      expect(r.status, MatchStatus.rematched);
      expect(r.dropped, isEmpty);
      expect(r.snapshot!.rows[4].text, 5);
      expect(r.snapshot!.rows[4].manual, isTrue);
    });

    test('indexes follow the titles when chapters are inserted', () async {
      await _setUpBook(_chapters(6), _chapters(6));
      await _matcher.ensure(_book);
      await _matcher.setTextChapter(_book, 2, 4);
      await _matcher.setNoMatch(_book, 0);
      _texts.titles[_text] = ['Preface', ..._chapters(6)];
      _audio.titles = ['Opening Credits', ..._chapters(6)];

      final r = await _matcher.ensure(_book);

      expect(r.dropped, isEmpty);
      final byAudio = {for (final x in r.snapshot!.rows) x.audio: x};
      expect(byAudio[3]!.text, 5);
      expect(byAudio[3]!.manual, isTrue);
      expect(byAudio[1]!.text, isNull);
      expect(byAudio[1]!.manual, isTrue);
    });

    test('dropped with titles when the text chapter is gone', () async {
      await _setUpBook(_chapters(6), _chapters(6));
      await _matcher.ensure(_book);
      await _matcher.setTextChapter(_book, 1, 3);
      _texts.titles[_text] = [..._chapters(6)]..removeAt(3);

      final r = await _matcher.ensure(_book);

      expect(r.droppedCount, 1);
      final d = r.dropped.single;
      expect((d.audioIndex, d.textIndex), (1, 3));
      expect((d.audioTitle, d.textTitle), ('Chapter 2', 'Chapter 4'));
      expect(d.reason, DropReason.textChapterGone);
      expect(r.snapshot!.rows.where((x) => x.manual), isEmpty);
    });

    test('dropped when the audio chapter is gone, No match too', () async {
      await _setUpBook(_chapters(6), _chapters(6));
      await _matcher.ensure(_book);
      await _matcher.setTextChapter(_book, 5, 5);
      await _matcher.setNoMatch(_book, 4);
      _audio.titles = _chapters(4);

      final r = await _matcher.ensure(_book);

      expect(r.dropped.map((d) => d.audioIndex), [4, 5]);
      expect(
        r.dropped.every((d) => d.reason == DropReason.audioChapterGone),
        isTrue,
      );
      expect(r.dropped[1].textTitle, 'Chapter 6');
      expect(r.dropped[0].textTitle, isNull);
    });

    test('No match stays unmatched on re-matching', () async {
      await _setUpBook(['Opening Credits', ..._chapters(4)], _chapters(4));
      await _matcher.ensure(_book);
      await _matcher.setNoMatch(_book, 1);
      _texts.titles[_text] = [..._chapters(4), 'Appendix'];

      final r = await _matcher.ensure(_book);

      expect(r.snapshot!.rows[1].text, isNull);
      expect(r.snapshot!.rows[1].manual, isTrue);
      expect(r.dropped, isEmpty);
    });

    test('automatic rows around a manual anchor stay monotonic', () async {
      await _setUpBook(_chapters(10), _chapters(10));
      await _matcher.ensure(_book);
      await _matcher.setTextChapter(_book, 4, 7);
      _texts.titles[_text] = [..._chapters(10), 'Epilogue'];

      final r = await _matcher.ensure(_book);

      final seen = [
        for (final x in r.snapshot!.rows)
          if (x.text != null) x.text!,
      ];
      expect(seen, orderedEquals([...seen]..sort()));
      expect(seen.toSet(), hasLength(seen.length));
      expect(r.snapshot!.rows[4].text, 7);
      expect(r.snapshot!.rows[3].text, 3);
    });

    test('the fixture: kept on re-read, dropped on text replacement', () async {
      final f = loadChapterMatchingFixture('manual-rows-survive');
      List<String> titles(String k) => [
        for (final c in f[k]! as List) (c! as Map)['title']! as String,
      ];
      final audio = titles('audio');
      final text = titles('text');
      final manual = (f['manual']! as List).single as Map;
      final a = (manual['audio']! as int) - 1;
      final t = (manual['text']! as int) - 1;
      await _setUpBook(audio, text);
      await _matcher.ensure(_book);
      await _matcher.setTextChapter(_book, a, t);

      _audio.titles = [...audio];
      final same = await _matcher.ensure(_book);
      expect(same.snapshot!.rows[a].text, t);
      expect(same.snapshot!.rows[a].manual, isTrue);
      expect(same.droppedCount, 0);

      final removed =
          ((f['afterTextReplaced']! as Map)['removedTextChapter']! as int) - 1;
      _texts.titles[_text] = [...text]..removeAt(removed);
      final gone = await _matcher.ensure(_book);
      final expected = f['afterTextReplaced']! as Map;
      expect(gone.droppedCount, expected['dropped']);
      expect(gone.snapshot!.rows.where((x) => x.manual), isEmpty);
    });
  });

  group('manual edits', () {
    test('set, no match, reset, validation', () async {
      await _setUpBook(_chapters(6), _chapters(6));
      await _matcher.ensure(_book);

      final e = await _matcher.setTextChapter(_book, 2, 4);
      expect(e.snapshot.rows[2].text, 4);
      expect(e.snapshot.rows[2].manual, isTrue);
      expect(e.snapshot.rows[2].confidence, 1);
      // The later chapters moved with it; the text ends before the last two.
      expect(_texts_(e.snapshot), [0, 1, 4, 5, null, null]);
      expect(e.changedAudio, [2, 3, 4, 5]);
      expect(e.movedLater, 1);
      expect(e.lost, [4, 5]);
      expect(e.snapshot.unmatchedText, [2, 3]);

      final n = await _matcher.setNoMatch(_book, 0);
      expect(n.snapshot.rows[0].text, isNull);
      expect(n.snapshot.rows[0].manual, isTrue);
      expect(n.changedAudio, [0]);
      expect(n.snapshot.summary.matched, 3);

      await expectLater(
        _matcher.setTextChapter(_book, 3, 4),
        throwsA(
          isA<MatchEditException>().having(
            (x) => x.problem,
            'problem',
            MatchEditProblem.textChapterTaken,
          ),
        ),
      );
      for (final (a, t, p) in [
        (-1, 0, MatchEditProblem.audioOutOfRange),
        (6, 0, MatchEditProblem.audioOutOfRange),
        (0, 6, MatchEditProblem.textOutOfRange),
        (0, -1, MatchEditProblem.textOutOfRange),
      ]) {
        await expectLater(
          _matcher.setTextChapter(_book, a, t),
          throwsA(isA<MatchEditException>().having((x) => x.problem, 'p', p)),
        );
      }
      expect((await _matcher.snapshot(_book))!.rows[2].text, 4);

      final r = await _matcher.resetToAutomatic(_book);
      expect(r.snapshot!.rows.where((x) => x.manual), isEmpty);
      expect(_texts_(r.snapshot!), [0, 1, 2, 3, 4, 5]);
      expect(r.dropped, isEmpty);
    });

    test('an edit before any match is refused', () async {
      await _setUpBook(_chapters(3), _chapters(3));
      await expectLater(
        _matcher.setNoMatch(_book, 0),
        throwsA(isA<MatchEditException>()),
      );
    });

    test('edits survive a new matcher and a no-change ensure', () async {
      await _setUpBook(_chapters(6), _chapters(6));
      await _matcher.ensure(_book);
      await _matcher.setTextChapter(_book, 2, 4);
      final m = _newMatcher();
      expect((await m.ensure(_book)).status, MatchStatus.unchanged);
      expect((await m.snapshot(_book))!.rows[2].text, 4);
    });

    test('concurrent calls for one book run one after the other', () async {
      await _setUpBook(_chapters(8), _chapters(8));
      final results = await Future.wait([
        _matcher.ensure(_book),
        _matcher.ensure(_book),
        _matcher.ensure(_book),
      ]);
      expect(results.map((r) => r.status), [
        MatchStatus.computed,
        MatchStatus.unchanged,
        MatchStatus.unchanged,
      ]);
      expect(_aligns, 1);

      await Future.wait([
        _matcher.setTextChapter(_book, 0, 1),
        _matcher.setNoMatch(_book, 5),
        _matcher.setTextChapter(_book, 2, 6),
      ]);
      final s = (await _matcher.snapshot(_book))!;
      expect(s.rows.where((x) => x.manual).map((x) => x.audio), [0, 2, 5]);
      expect(s.rows[0].text, 1);
      expect(s.rows[2].text, 6);
      expect(s.rows[5].text, isNull);
    });

    test('a failing call does not block the next one', () async {
      await _setUpBook(_chapters(3), _chapters(3));
      await _matcher.ensure(_book);
      await expectLater(
        _matcher.setNoMatch(_book, 9),
        throwsA(isA<MatchEditException>()),
      );
      expect(
        (await _matcher.setNoMatch(_book, 1)).snapshot.rows[1].manual,
        isTrue,
      );
    });
  });

  group('alignChapters fixed rows', () {
    test('no fixed rows gives the same result as before', () {
      final a = _chapters(12);
      final t = ['Preface', ..._chapters(12)];
      expect(alignChapters(a, t, fixed: const {}), alignChapters(a, t));
    });

    test('anchors are forced, others avoid their chapters', () {
      final r = alignChapters(
        _chapters(6),
        _chapters(6),
        fixed: {2: 4, 5: null},
      );
      expect(r.pairFor(2)!.text, 4);
      expect(r.pairFor(2)!.confidence, 1);
      expect(r.pairFor(2)!.uncertain, isFalse);
      expect(r.pairFor(5), isNull);
      expect(r.pairs.where((p) => p.text == 4), hasLength(1));
      final texts = r.pairs.map((p) => p.text).toList();
      expect(texts, orderedEquals([...texts]..sort()));
    });

    test(
      'a crossing row stays the user\'s and out-of-range ones are ignored',
      () {
        final r = alignChapters(
          _chapters(5),
          _chapters(5),
          fixed: {1: 3, 2: 1, 99: 0, 0: 99},
        );
        expect(r.pairFor(1)!.text, 3);
        expect(r.pairFor(2)!.text, 1);
        expect(r.pairFor(0)!.text, 0);
      },
    );

    test('works in the over-limit fallback', () {
      const n = kMaxAlignChapters + 5;
      final r = alignChapters(
        List.filled(n, 'x'),
        List.filled(n, 'y'),
        fixed: {0: 7, 3: null},
      );
      expect(r.overLimit, isTrue);
      expect(r.pairFor(0)!.text, 7);
      expect(r.pairFor(3), isNull);
      expect(r.pairFor(7)!.text, 14);
    });
  });

  group('a correction moves the later chapters', () {
    final half = [
      for (var i = 1; i <= 5; i++) 'Chapter $i',
      'Chapter 5.5',
      for (var i = 6; i <= 8; i++) 'Chapter $i',
    ];

    /// Makes the stored fingerprint an old one, so [ChapterMatcher.ensure]
    /// matches again from scratch.
    Future<void> makeStale() => _w.db.customStatement(
      'UPDATE settings SET value = replace(value, \'"fp":"\', '
      '\'"fp":"old\') WHERE key = ?',
      [matchMetaKey(_book)],
    );

    /// The rows as the version before this rule left them: only the
    /// corrected row changed.
    Future<void> storeOldRows(Map<int, int> corrected) async {
      final store = ChapterMatchStore(_w.db);
      final stored = (await store.read(_book))!;
      await store.write(_book, [
        for (final r in stored.rows)
          if (corrected[r.audio] case final t?)
            MatchRow(
              audio: r.audio,
              text: t,
              confidence: 1,
              uncertain: false,
              manual: true,
            )
          else if (corrected.containsValue(r.text))
            unmatchedRow(r.audio)
          else
            r,
      ], stored.meta!);
    }

    Future<void> addPoint(int chapter, int word) => _w.db
        .into(_w.db.textCorrectionPoints)
        .insert(
          TextCorrectionPointsCompanion.insert(
            bookId: _book,
            audioChapterId: audioChapterIdOf(chapter),
            audioMs: 1000 * word,
            textBlock: 0,
            wordOffset: word,
            createdAt: DateTime.utc(2026, 12, 1),
          ),
        );
    Future<List<Object>> points() async => [
      for (final p
          in await (_w.db.select(_w.db.textCorrectionPoints)..orderBy([
                (t) => OrderingTerm.asc(t.audioChapterId),
                (t) => OrderingTerm.asc(t.audioMs),
              ]))
              .get())
        (p.audioChapterId, p.audioMs, p.wordOffset, p.createdAt),
    ];

    test('the edit says how many moved; the rows are automatic', () async {
      await _setUpBook(_chapters(9), half);
      await _matcher.ensure(_book);

      final e = await _matcher.setTextChapter(_book, 5, 5);

      expect(_texts_(e.snapshot), [0, 1, 2, 3, 4, 5, 6, 7, 8]);
      expect(e.movedLater, 3);
      expect(e.lost, isEmpty);
      expect(e.snapshot.rows.where((r) => r.manual).map((r) => r.audio), [5]);
      expect(e.snapshot.summary.text, '9 of 9 audio chapters matched');
    });

    test('a re-match gives the rows of the edits', () async {
      await _setUpBook(
        ['Opening credits', ..._chapters(12)],
        [...half, 'Chapter 9', 'Interlude', 'Chapter 11', 'Notes'],
      );
      await _matcher.ensure(_book);
      await _matcher.setTextChapter(_book, 6, 5);
      await _matcher.setNoMatch(_book, 8);
      final e = await _matcher.setTextChapter(_book, 11, 10);

      await makeStale();
      final again = await _matcher.ensure(_book);

      expect(again.status, MatchStatus.rematched);
      expect(again.snapshot!.rows, e.snapshot.rows);
    });

    test('the shift survives a re-read that adds chapters', () async {
      await _setUpBook(_chapters(9), half);
      await _matcher.ensure(_book);
      await _matcher.setTextChapter(_book, 5, 5);
      _audio.titles = ['Opening credits', ..._chapters(9)];

      final r = await _matcher.ensure(_book);

      expect(_texts_(r.snapshot!), [null, 0, 1, 2, 3, 4, 5, 6, 7, 8]);
    });

    test('a restored backup (the manual rows alone) gives the same rows and '
        'keeps their correction points', () async {
      await _setUpBook(_chapters(9), half);
      await _matcher.ensure(_book);
      final e = await _matcher.setTextChapter(_book, 5, 5);
      await _w.db.customStatement(
        "DELETE FROM text_chapter_matches WHERE origin <> 'manual'",
      );
      await _w.db.customStatement('DELETE FROM settings');
      await addPoint(0, 3);
      await addPoint(5, 7);
      final before = await points();

      final r = await _newMatcher().ensure(_book);

      expect(r.snapshot!.rows, e.snapshot.rows);
      expect(await points(), before);
    });

    test('undo restores rows, origins and correction points', () async {
      await _setUpBook(_chapters(9), half);
      await _matcher.ensure(_book);
      await _matcher.setNoMatch(_book, 7);
      final before = (await _matcher.snapshot(_book))!.rows;
      for (final (c, w) in [(1, 4), (5, 7), (5, 9), (6, 2)]) {
        await addPoint(c, w);
      }
      final pointsBefore = await points();

      final e = await _matcher.setTextChapter(_book, 5, 5);
      expect(await points(), hasLength(1));
      // A point set on the moved chapter belongs to the match undone.
      await addPoint(6, 50);
      final undone = await _matcher.undo(_book, e.undo);

      expect(undone.rows, before);
      expect((await _matcher.snapshot(_book))!.rows, before);
      expect(await points(), pointsBefore);
      expect((await _matcher.ensure(_book)).status, MatchStatus.unchanged);
    });

    test('undo is refused after another change or without the text', () async {
      await _setUpBook(_chapters(9), half);
      await _matcher.ensure(_book);
      final first = await _matcher.setTextChapter(_book, 5, 5);
      final second = await _matcher.setNoMatch(_book, 0);
      final expired = throwsA(
        isA<MatchEditException>().having(
          (x) => x.problem,
          'problem',
          MatchEditProblem.undoExpired,
        ),
      );
      await expectLater(_matcher.undo(_book, first.undo), expired);
      await _matcher.undo(_book, second.undo);
      // Back at what the first edit left: that one can be undone again.
      await _matcher.undo(_book, first.undo);

      final third = await _matcher.setTextChapter(_book, 5, 5);
      _texts.titles[_text] = [...half, 'Epilogue'];
      await _matcher.ensure(_book);
      await expectLater(_matcher.undo(_book, third.undo), expired);
    });

    test('reset to automatic discards everything', () async {
      await _setUpBook(_chapters(9), half);
      final auto = (await _matcher.ensure(_book)).snapshot!.rows;
      await _matcher.setTextChapter(_book, 5, 5);
      expect((await _matcher.resetToAutomatic(_book)).snapshot!.rows, auto);
    });

    group('rows saved before this rule', () {
      test('stay as they are, also in a new session', () async {
        await _setUpBook(_chapters(9), half);
        await _matcher.ensure(_book);
        await storeOldRows({5: 5});
        final r = await _newMatcher().ensure(_book);
        expect(r.status, MatchStatus.unchanged);
        expect(_texts_(r.snapshot!), [0, 1, 2, 3, 4, 5, 7, 8, null]);
      });

      test('a new correction moves only the chapters after it', () async {
        final text = [...half, 'Chapter 9', 'Chapter 10'];
        await _setUpBook(_chapters(10), text);
        await _matcher.ensure(_book);
        await storeOldRows({2: 5, 8: 9});
        final old = (await _matcher.snapshot(_book))!;
        expect(_texts_(old), [0, 1, 5, 3, 4, 6, 7, 8, 9, 10]);

        final e = await _matcher.setTextChapter(_book, 6, 6);

        expect(_texts_(e.snapshot), [0, 1, 5, 3, 4, null, 6, 7, 9, 10]);
        expect(await _matcher.undo(_book, e.undo).then(_texts_), _texts_(old));
      });

      test('"No match" there changes one row', () async {
        await _setUpBook(_chapters(9), half);
        await _matcher.ensure(_book);
        await storeOldRows({5: 5});
        final e = await _matcher.setNoMatch(_book, 6);
        expect(_texts_(e.snapshot), [0, 1, 2, 3, 4, 5, null, 8, null]);
      });
    });
  });

  group('hostile sizes', () {
    test('1000 chapters on both sides, twice, with a manual row', () async {
      final titles = _chapters(1000);
      await _setUpBook(titles, titles);
      final sw = Stopwatch()..start();
      final r = await _matcher.ensure(_book);
      expect(r.snapshot!.summary.matched, 1000);
      await _matcher.setTextChapter(_book, 10, 20);
      _texts.titles[_text] = [...titles, 'Appendix'];
      final again = await _matcher.ensure(_book);
      expect(again.dropped, isEmpty);
      expect(again.snapshot!.rows[10].text, 20);
      expect(sw.elapsed, lessThan(budget(const Duration(seconds: 20))));
    });

    test('more than the alignment limit falls back, still stores', () async {
      const n = kMaxAlignChapters + 200;
      await _setUpBook(_chapters(n), _chapters(n));
      final r = await _matcher.ensure(_book);
      expect(r.snapshot!.overLimit, isTrue);
      expect(r.snapshot!.rows, hasLength(n));
      expect(r.snapshot!.summary.matched, kMaxAlignChapters);
      expect((await _matcher.ensure(_book)).status, MatchStatus.unchanged);
      final back = (await _newMatcher().snapshot(_book))!;
      expect(back.summary.toCheck, kMaxAlignChapters);
      expect(back.rows.first.uncertain, isTrue);
      expect(back.rows.last.uncertain, isFalse);
    });

    test('very long titles are clipped before storing', () async {
      final long = 'Chapter 1 ${'x' * 5000}';
      await _setUpBook([long], [long]);
      final r = await _matcher.ensure(_book);
      expect(r.snapshot!.stored.meta!.audioTitles.single.length, lessThan(600));
      expect((await _matcher.ensure(_book)).status, MatchStatus.unchanged);
    });
  }, tags: 'security');

  group('link lifecycle', () {
    late CompanionTextService service;
    late DriftLibraryRepository repo;
    late LibraryDeleter deleter;

    setUp(() {
      repo = DriftLibraryRepository(_w.db);
      deleter = LibraryDeleter(
        repository: repo,
        resolver: StorageResolver(FixedStorageRoot(_w.storage)),
        fileSystem: const IoImportFileSystem(),
        launcher: RecordingBookLauncher([]),
      );
      service = _w.newService(
        onLinked: (b, t, r) => _matcher.recomputeAfterLink(b, t, r),
      );
      _texts.anyText = _chapters(3);
    });

    Future<CompanionTextLink> link({
      bool replace = false,
      String? title,
    }) async {
      if (title != null) _w.converter.title = title;
      final source = await _w.pick('b.epub', _w.fixture('sample-book.epub'));
      final o = await service
          .link(source, bookId: _book, replace: replace)
          .outcome;
      expect(o, isA<CompanionLinked>(), reason: '$o');
      return (o as CompanionLinked).link;
    }

    test('linking computes the matches through the hook', () async {
      await _w.addBook('Dracula');
      _audio.titles = _chapters(3);
      final l = await link();
      expect(l.bookId, _book);
      final s = await _matcher.snapshot(_book);
      expect(s!.summary.text, '3 of 3 audio chapters matched');
      expect(_aligns, 1);
    });

    test('keep file then relink restores the rows; replace removes', () async {
      await _w.addBook('Dracula');
      _audio.titles = _chapters(3);
      final l = await link();
      await _matcher.setTextChapter(_book, 0, 2);
      final before = (await _matcher.snapshot(_book))!.rows;

      await service.unlink(_book, choice: UnlinkChoice.keepFile);
      expect(await _matcher.snapshot(_book), isNull); // no link: not shown
      expect(await _w.manualMatches(_book), 1); // but preserved

      final o = await service.linkUnlinkedText(l.id, bookId: _book);
      expect((o as CompanionLinked).restored, isTrue);
      final after = await _matcher.snapshot(_book);
      expect(after!.rows, before);
      expect(_aligns, 1); // the restore did not re-align

      await link(replace: true, title: 'Other');
      final replaced = (await _matcher.snapshot(_book))!;
      expect(replaced.rows.where((x) => x.manual), isEmpty);
      expect(replaced.rows[0].text, 0);
      expect(_aligns, 2);
    });

    test('delete file and delete audiobook remove rows and details', () async {
      await _w.addBook('Dracula');
      _audio.titles = _chapters(3);
      final l = await link();
      await service.unlink(_book, choice: UnlinkChoice.keepFile);
      expect(await service.deleteUnlinkedText(l.id), isTrue);
      expect(await _matchSettings(), isEmpty);
      expect(await _w.bookData(_book), (
        matches: 0,
        positions: 0,
        corrections: 0,
      ));

      await _w.addBook('Carmilla');
      _texts.titles['t2'] = _chapters(3);
      await _insertText('t2', bookId: 'book-carmilla');
      await _matcher.ensure('book-carmilla');
      expect(await _matchSettings(), hasLength(1));
      await deleter.delete('book-carmilla', alsoDeleteText: false);
      expect(await _matchSettings(), isEmpty);
    });

    test('another text taking the link removes the rows and details', () async {
      await _w.addBook('Dracula');
      _audio.titles = _chapters(3);
      await link();
      await _matcher.setNoMatch(_book, 1);
      await link(replace: true, title: 'Other');
      expect(
        (await _matcher.snapshot(_book))!.rows.any((x) => x.manual),
        isFalse,
      );
    });

    test('the details are left out of a backup', () {
      expect(isBackupSettingExcluded(matchMetaKey(_book), '{}'), isTrue);
    });
  });
}

Future<List<String>> _matchSettings() async => [
  for (final s in await _w.db.select(_w.db.settings).get())
    if (s.key.startsWith(matchMetaPrefix)) s.key,
];
