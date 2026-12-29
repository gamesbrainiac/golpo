// Tests of the correction point store (add-companion-texts task 3.18):
// the replacement rule (example and property), persistence across a reopen,
// what each match change and link change discards or keeps, clearing, and the
// `companionTexts` backup entries (golden round trip, old and hostile ones).
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../bdd/runner.dart' show findRepoRoot;
import '../../support/backup_test_support.dart';
import '../../support/companion_backup_device.dart';
import '../../support/companion_link_world.dart';
import '../../support/correction_points_support.dart';

/// Regenerate the golden with GOLPO_UPDATE_GOLDENS=1.
final _update = Platform.environment['GOLPO_UPDATE_GOLDENS'] == '1';
final _golden = File(
  '${findRepoRoot().path}/packages/golpo_core/test/fixtures/backup/corrections.json',
);

const _minute = 60000;
const _duration = 40 * _minute;

TextCorrectionPoint _p(int ms, int word, [int created = 0]) =>
    TextCorrectionPoint(
      bookId: 'b',
      audioChapterId: '5',
      audioMs: ms,
      textBlock: 0,
      wordOffset: word,
      createdAt: DateTime.utc(2026, 1, 1).add(Duration(seconds: created)),
    );

List<(int, int)> _shape(Iterable<TextCorrectionPoint> ps) => [
  for (final p in ps) (p.audioMs, p.wordOffset),
];

bool _strict(List<TextCorrectionPoint> ps) {
  for (var i = 1; i < ps.length; i++) {
    if (ps[i].audioMs <= ps[i - 1].audioMs ||
        ps[i].wordOffset <= ps[i - 1].wordOffset) {
      return false;
    }
  }
  return true;
}

late CompanionLinkWorld _w;
late CorrectionAudio _audio;
late CorrectionTexts _texts;
late ChapterMatcher _matcher;
late CorrectionPointStore _store;
const _book = 'book-dracula';

Future<String> _linkedBook({int chapters = 8, bool addBook = true}) async {
  if (addBook) await _w.addBook('Dracula');
  _audio.titles = chapterNames(chapters);
  _texts.titles = chapterNames(chapters);
  await _w.db
      .into(_w.db.companionTexts)
      .insert(
        CompanionTextsCompanion.insert(
          id: 'text-1',
          bookId: const Value(_book),
          format: 'epub',
          title: 'T',
          sourceKind: 'device',
          size: 1,
          sha256: 'x',
          convertedVersion: 1,
          importedAt: DateTime.utc(2026, 1, 1),
        ),
      );
  await _matcher.ensure(_book);
  return _book;
}

Future<CorrectionOutcome> _add(
  CorrectionPointStore s,
  String book,
  int chapter,
  int ms,
  int word,
) => s.add(
  bookId: book,
  audioChapter: chapter,
  audioMs: ms,
  word: word,
  chapter: correctionChapter,
  durationMs: _duration,
);

void main() {
  setUp(() {
    _w = CompanionLinkWorld.create();
    _audio = CorrectionAudio();
    _texts = CorrectionTexts();
    _matcher = ChapterMatcher(
      database: _w.db,
      audio: AudioChapterSource(_audio),
      texts: _texts,
    );
    _store = CorrectionPointStore(_w.db);
  });
  tearDown(() => _w.dispose());

  group('replacement rule', () {
    test('a contradicting point replaces the earlier ones', () {
      final out = insertCorrection([
        _p(10 * _minute, 30),
        _p(20 * _minute, 60),
      ], _p(15 * _minute, 70, 1));
      expect(_shape(out), [(10 * _minute, 30), (15 * _minute, 70)]);
    });

    test('earlier audio with a later word, and the same audio or word', () {
      expect(
        _shape(insertCorrection([_p(100, 50), _p(200, 60)], _p(300, 55, 1))),
        [(100, 50), (300, 55)],
      );
      expect(
        _shape(insertCorrection([_p(100, 50), _p(200, 60)], _p(50, 55, 1))),
        [(50, 55), (200, 60)],
      );
      expect(_shape(insertCorrection([_p(100, 50)], _p(100, 70, 1))), [
        (100, 70),
      ]);
      expect(_shape(insertCorrection([_p(100, 50)], _p(200, 50, 1))), [
        (200, 50),
      ]);
    });

    test('property: random inserts stay strictly monotonic and keep the '
        'newest point', () {
      final random = Random(318);
      for (var run = 0; run < 200; run++) {
        var points = <TextCorrectionPoint>[];
        for (var i = 0; i < 40; i++) {
          final p = _p(random.nextInt(60), 1 + random.nextInt(60), i);
          points = insertCorrection(points, p, cap: 12);
          expect(_strict(points), isTrue, reason: '$points');
          expect(_shape(points), contains((p.audioMs, p.wordOffset)));
          expect(points.length, lessThanOrEqualTo(12));
        }
      }
    });

    test('the cap drops the oldest point, never the new one', () {
      var points = <TextCorrectionPoint>[];
      for (var i = 1; i <= 5; i++) {
        points = insertCorrection(points, _p(i * 10, i * 10, i), cap: 3);
      }
      expect(_shape(points), [(30, 30), (40, 40), (50, 50)]);
    });
  });

  group('the store', () {
    test(
      'adds, clamps, is idempotent, sorts and reports what it removed',
      () async {
        final book = await _linkedBook();
        var out = await _add(_store, book, 5, 10 * _minute, 300);
        expect(out.status, CorrectionStatus.stored);
        expect(out.points.single.textBlock, 2);
        await _add(_store, book, 5, 20 * _minute, 600);
        out = await _add(_store, book, 5, 15 * _minute, 700);
        expect(_shape(out.points), [(10 * _minute, 300), (15 * _minute, 700)]);
        expect(_shape(out.removed), [(20 * _minute, 600)]);

        final again = await _add(_store, book, 5, 15 * _minute, 700);
        expect(again.points, out.points);
        expect(again.removed, isEmpty);

        final clamped = await _add(_store, book, 6, 99 * _minute, 5000);
        expect(_shape(clamped.points), [(_duration, 1000)]);
        expect(clamped.points.single.textBlock, 9);
        final low = await _add(_store, book, 7, -5, 0);
        expect(_shape(low.points), [(0, 1)]);
        expect(await _store.pointsFor(book, 5), out.points);
      },
    );

    test('refuses without a link, words or duration', () async {
      await _w.addBook('Dracula');
      expect(
        (await _add(_store, _book, 0, 1, 1)).status,
        CorrectionStatus.noText,
      );
      final book = await _linkedBook(addBook: false);
      final empty = ChapterWordIndex(
        id: 'e',
        totalWords: 0,
        matter: MatterPlacement.body,
        blockStarts: Int32List(0),
      );
      expect(
        (await _store.add(
          bookId: book,
          audioChapter: 0,
          audioMs: 1,
          word: 1,
          chapter: empty,
          durationMs: 1000,
        )).status,
        CorrectionStatus.noEstimate,
      );
      expect(
        (await _store.add(
          bookId: book,
          audioChapter: 0,
          audioMs: 1,
          word: 1,
          chapter: correctionChapter,
          durationMs: 0,
        )).status,
        CorrectionStatus.noEstimate,
      );
      expect(await _store.pointsFor(book, 0), isEmpty);
    });

    test('keeps at most the cap per chapter', () async {
      final book = await _linkedBook();
      const cap = CompanionTextLimits.maxCorrectionPointsPerChapter;
      for (var i = 1; i <= cap + 5; i++) {
        await _store.add(
          bookId: book,
          audioChapter: 1,
          audioMs: i,
          word: i,
          chapter: ChapterWordIndex(
            id: 'big',
            totalWords: 100000,
            matter: MatterPlacement.body,
            blockStarts: Int32List.fromList([0]),
          ),
          durationMs: 1 << 30,
          now: DateTime.utc(2026, 1, 1).add(Duration(seconds: i)),
        );
      }
      final points = await _store.pointsFor(book, 1);
      expect(points, hasLength(cap));
      expect(points.first.audioMs, 6);
      expect(points.last.audioMs, cap + 5);
    });

    test('clear per chapter and per book; the stream follows', () async {
      final book = await _linkedBook();
      await _add(_store, book, 3, 1000, 10);
      await _add(_store, book, 5, 1000, 10);
      await _add(_store, book, 5, 2000, 20);
      final seen = <int>[];
      final sub = _store.watch(book, 5).listen((p) => seen.add(p.length));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(await _store.clearChapter(book, 5), 2);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(await _store.pointsFor(book, 3), hasLength(1));
      expect(await _store.pointsFor(book, 5), isEmpty);
      expect(seen, containsAllInOrder([2, 0]));
      await sub.cancel();

      await _add(_store, book, 5, 1000, 10);
      expect(await _store.clearBook(book), 2);
      expect((await _w.bookData(book)).corrections, 0);
    });

    test('points of an unlinked text stay hidden', () async {
      final book = await _linkedBook();
      await _add(_store, book, 2, 1000, 10);
      await _w.db.markPreserved(book, 'text-1');
      await (_w.db.update(_w.db.companionTexts))
          .write(const CompanionTextsCompanion(bookId: Value(null)));
      expect(await _store.pointsFor(book, 2), isEmpty);
      expect((await _w.bookData(book)).corrections, 1);
    });
  });

  test('points survive a reopen of the database file', () async {
    final dir = Directory.systemTemp.createTempSync('golpo_corr_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/lib.sqlite');
    var db = LibraryDatabase(NativeDatabase(file));
    await db
        .into(db.items)
        .insert(
          ItemsCompanion.insert(
            id: 'b',
            kind: ItemKind.book,
            title: 'B',
            addedAt: DateTime.utc(2026, 1, 1),
          ),
        );
    await db
        .into(db.companionTexts)
        .insert(
          CompanionTextsCompanion.insert(
            id: 't',
            bookId: const Value('b'),
            format: 'epub',
            title: 'T',
            sourceKind: 'device',
            size: 1,
            sha256: 'x',
            convertedVersion: 1,
            importedAt: DateTime.utc(2026, 1, 1),
          ),
        );
    await _add(CorrectionPointStore(db), 'b', 4, 1000, 100);
    await _add(CorrectionPointStore(db), 'b', 4, 2000, 200);
    await db.close();

    db = LibraryDatabase(NativeDatabase(file));
    final points = await CorrectionPointStore(db).pointsFor('b', 4);
    await db.close();
    expect(_shape(points), [(1000, 100), (2000, 200)]);
    expect(points.map((p) => p.textBlock), [0, 1]);
  });

  group('discard and preserve', () {
    test('changing one chapter\'s match discards only that chapter', () async {
      final book = await _linkedBook();
      for (final c in [3, 5]) {
        await _add(_store, book, c, 1000, 10);
        await _add(_store, book, c, 2000, 20);
      }
      final before3 = await _store.pointsFor(book, 3);

      final edit = await _matcher.setTextChapter(book, 5, 6);

      expect(edit.changedAudio, contains(5));
      expect(await _store.pointsFor(book, 5), isEmpty);
      expect(await _store.pointsFor(book, 3), before3);
    });

    test('a chapter that loses its text to a manual edit loses its points; '
        'No match too; setting the same match again keeps them', () async {
      final book = await _linkedBook();
      for (final c in [1, 2, 4]) {
        await _add(_store, book, c, 1000, 10);
      }
      await _matcher.setTextChapter(book, 4, 4); // same text chapter
      expect(await _store.pointsFor(book, 4), hasLength(1));

      await _matcher.setTextChapter(book, 1, 2); // takes chapter 2's text
      expect(await _store.pointsFor(book, 1), isEmpty);
      expect(await _store.pointsFor(book, 2), isEmpty);

      await _matcher.setNoMatch(book, 4);
      expect(await _store.pointsFor(book, 4), isEmpty);
    });

    test('reset to automatic discards the chapters it changes only', () async {
      final book = await _linkedBook();
      await _matcher.setTextChapter(book, 5, 6);
      await _add(_store, book, 5, 1000, 10);
      await _add(_store, book, 2, 1000, 10);

      await _matcher.resetToAutomatic(book);

      expect(await _store.pointsFor(book, 5), isEmpty);
      expect(await _store.pointsFor(book, 2), hasLength(1));
    });

    test('a re-match keeps the points of unchanged chapters and discards '
        'those whose titles or text changed', () async {
      final book = await _linkedBook();
      for (final c in [0, 3, 7]) {
        await _add(_store, book, c, 1000, 10);
      }
      // A chapter 4 is renamed on both sides: re-match runs, chapter 0 and 3
      // keep their pairs.
      _audio.titles[7] = 'Epilogue';
      _texts.titles[7] = 'Epilogue';
      final result = await _matcher.ensure(book);
      expect(result.status, MatchStatus.rematched);
      expect(await _store.pointsFor(book, 0), hasLength(1));
      expect(await _store.pointsFor(book, 3), hasLength(1));
      expect(await _store.pointsFor(book, 7), isEmpty);
    });

    test(
      'a converter version change of the text discards its points',
      () async {
        final book = await _linkedBook();
        await _add(_store, book, 2, 1000, 10);
        await _w.db.dropCorrectionPointsOfText('other');
        expect(await _store.pointsFor(book, 2), hasLength(1));
        await _w.db.dropCorrectionPointsOfText('text-1');
        expect(await _store.pointsFor(book, 2), isEmpty);
      },
    );

    Future<(String, CompanionTextLink)> linked() async {
      final book = await _w.addBook('Carmilla', chapters: 2);
      _w.converter.title = 'The Sample';
      final source = await _w.pick('b.epub', _w.fixture('sample-book.epub'));
      final out = await _w.service.link(source, bookId: book).outcome;
      final link = (out as CompanionLinked).link;
      await _add(_store, book, 1, 1000, 10);
      await _add(_store, book, 1, 2000, 20);
      return (book, link);
    }

    test('unlink with Keep file preserves, relinking restores', () async {
      final (book, text) = await linked();
      await _w.service.unlink(book, choice: UnlinkChoice.keepFile);
      expect((await _w.bookData(book)).corrections, 2);
      expect(await _store.pointsFor(book, 1), isEmpty);

      await _w.service.linkUnlinkedText(text.id, bookId: book);

      expect(await _store.pointsFor(book, 1), hasLength(2));
    });

    test('unlink with Delete file discards', () async {
      final (book, _) = await linked();
      await _w.service.unlink(book, choice: UnlinkChoice.deleteFile);
      expect((await _w.bookData(book)).corrections, 0);
    });

    test('another text taking the link discards', () async {
      final (book, _) = await linked();
      _w.converter.title = 'Another';
      final source = await _w.pick('c.epub', _w.fixture('sample-book.epub'));
      final out = await _w.service
          .link(source, bookId: book, replace: true)
          .outcome;
      expect(out, isA<CompanionLinked>(), reason: '$out');
      expect((await _w.bookData(book)).corrections, 0);
    });
  });

  group('backup', () {
    late CompanionBackupDevice a;
    late CompanionBackupDevice b;
    setUp(() {
      a = CompanionBackupDevice();
      b = CompanionBackupDevice();
    });
    tearDown(() async {
      await a.close();
      await b.close();
    });

    Future<void> seedPoints(CompanionBackupDevice d) async {
      await d.book('x');
      await d.insertText('t-x', bookId: 'x');
      final s = CorrectionPointStore(d.db);
      var n = 0;
      for (final (chapter, ms, word) in [
        (2, 60000, 100),
        (2, 120000, 400),
        (5, 30000, 50),
      ]) {
        await s.add(
          bookId: 'x',
          audioChapter: chapter,
          audioMs: ms,
          word: word,
          chapter: correctionChapter,
          durationMs: _duration,
          now: DateTime.utc(2026, 12, 1, 10, 0, n++),
        );
      }
    }

    Map<String, Object?> sectionOf(List<int> backup) => jsonDecode(
      readZip(Uint8List.fromList(backup))['sections/companionTexts.json']!.text,
    ) as Map<String, Object?>;

    test('golden export and restore with the text file reattached', () async {
      await seedPoints(a);
      final backup = await a.export();
      final text = readZip(
        Uint8List.fromList(backup),
      )['sections/companionTexts.json']!.text;
      final corrections =
          ((sectionOf(backup)['books']! as List).single as Map)['corrections'];
      final pretty = const JsonEncoder.withIndent('  ').convert(corrections);
      if (_update) _golden.writeAsStringSync('$pretty\n');
      expect('$pretty\n', _golden.readAsStringSync());
      expect(text, isNot(contains('/')));

      await b.import(backup, BackupImportMode.replace);
      final store = CorrectionPointStore(b.db);
      expect(_shape(await store.pointsFor('x', 2)), [
        (60000, 100),
        (120000, 400),
      ]);
      expect(_shape(await store.pointsFor('x', 5)), [(30000, 50)]);
      expect(
        (await store.pointsFor(
          'x',
          2,
        )).map((p) => p.createdAt.millisecondsSinceEpoch),
        [
          DateTime.utc(2026, 12, 1, 10).millisecondsSinceEpoch,
          DateTime.utc(2026, 12, 1, 10, 0, 1).millisecondsSinceEpoch,
        ],
      );
      // A second import changes nothing.
      await b.import(backup, BackupImportMode.replace);
      expect((await b.data('x')).corrections, 3);
    });

    test('an old backup without corrections imports cleanly', () async {
      await seedPoints(a);
      final backup = await a.export();
      final doc = sectionOf(backup);
      for (final book in doc['books']! as List) {
        (book as Map).remove('corrections');
      }
      // A missing list is "invalid" for the entry: the book is skipped but
      // the texts import; an empty list is the format an older build wrote.
      for (final book in doc['books']! as List) {
        (book as Map)['corrections'] = <Object?>[];
      }
      await b.import(
        await a.export(sections: _crafted(doc)),
        BackupImportMode.replace,
      );
      expect(await b.service.linkOf('x'), isNotNull);
      expect((await b.data('x')).corrections, 0);
    });

    test('hostile points are dropped and the rest stays monotonic', () async {
      await seedPoints(a);
      final doc = sectionOf(await a.export());
      Map<String, Object?> point(
        Object? chapter,
        Object? ms,
        Object? word, [
        int at = 0,
      ]) => {
        'audioChapterId': chapter,
        'audioMs': ms,
        'textBlock': 0,
        'wordOffset': word,
        'createdAtMs': at,
      };
      final book = (doc['books']! as List).single as Map;
      book['corrections'] = [
        point('3', 1000, 10, 1),
        point('3', 2000, 20, 2),
        point('3', 1500, 5, 3), // contradicts the 2000 point? no: replaces
        point('3', -1, 5), // negative ms
        point('3', 1, 0), // word below 1
        point('03', 1, 1), // not canonical
        point('x', 1, 1), // not an index
        point('999999', 1, 1), // over the chapter limit
        point('4', 'a', 1),
        point('4', 1 << 41, 1),
        'junk',
        point('6', 100, 10, 1),
        point('6', 100, 20, 2), // same audio: newest wins
      ];
      await b.import(
        await a.export(sections: _crafted(doc)),
        BackupImportMode.replace,
      );
      final store = CorrectionPointStore(b.db);
      final three = await store.pointsFor('x', 3);
      expect(_strict(three), isTrue);
      expect(three.map((p) => p.audioMs), contains(1500));
      expect(_shape(await store.pointsFor('x', 6)), [(100, 20)]);
      expect(await store.pointsFor('x', 4), isEmpty);
      expect((await b.data('x')).corrections, three.length + 1);
    }, tags: 'security');

    test('an absurd number of points in one chapter is capped', () async {
      await seedPoints(a);
      final doc = sectionOf(await a.export());
      final book = (doc['books']! as List).single as Map;
      book['corrections'] = [
        for (var i = 1; i <= 1000; i++)
          {
            'audioChapterId': '1',
            'audioMs': i,
            'textBlock': 0,
            'wordOffset': i,
            'createdAtMs': i,
          },
      ];
      await b.import(
        await a.export(sections: _crafted(doc)),
        BackupImportMode.replace,
      );
      expect(
        (await b.data('x')).corrections,
        CompanionTextLimits.maxCorrectionPointsPerChapter,
      );
    });
  });
}

BackupSectionRegistry _crafted(Map<String, Object?> doc) =>
    BackupSectionRegistry()..register(
      FunctionBackupSection(
        id: 'companionTexts',
        version: 1,
        export: (_) async => BackupSectionExport(doc),
      ),
    );
