// Tests of the places found by listening (locate-by-listening task 5.1,
// design D7): the user's own points always win and are never written, the
// newer heard point wins, undo, everything that removes them, the backup that
// does not hold them, and a property test over both kinds.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../../support/backup_test_support.dart';
import '../../support/companion_backup_device.dart';
import '../../support/companion_link_world.dart';
import '../../support/correction_points_support.dart';
import '../../support/delete_test_world.dart' show RecordingBookLauncher;

const _minute = 60000;
const _duration = 40 * _minute;

/// A point of either kind, small enough to write in a list.
typedef _At = (int ms, int word);

List<_At> _shape(Iterable<TextCorrectionPoint> ps) => [
  for (final p in ps) (p.audioMs, p.wordOffset),
];

Future<HeardPointOutcome> _hear(
  LibraryDatabase db,
  String book,
  int chapter,
  _At at, {
  int second = 0,
}) => HeardPointStore(db).add(
  bookId: book,
  audioChapter: chapter,
  audioMs: at.$1,
  word: at.$2,
  chapter: correctionChapter,
  durationMs: _duration,
  now: DateTime.utc(2026, 12, 27, 10, 0, second, 345),
);

Future<CorrectionOutcome> _mark(
  LibraryDatabase db,
  String book,
  int chapter,
  _At at,
) => CorrectionPointStore(db).add(
  bookId: book,
  audioChapter: chapter,
  audioMs: at.$1,
  word: at.$2,
  chapter: correctionChapter,
  durationMs: _duration,
  now: DateTime.utc(2026, 12, 27, 9),
);

/// Every column of the user's own rows, as stored.
Future<List<Map<String, Object?>>> _ownBytes(LibraryDatabase db) async => [
  for (final r
      in await db
          .customSelect('SELECT * FROM text_correction_points ORDER BY rowid')
          .get())
    r.data,
];

Future<int> _heardRows(LibraryDatabase db) async =>
    (await db.select(db.textHeardPoints).get()).length;

void main() {
  late CompanionLinkWorld w;
  late LibraryDatabase db;
  late CorrectionAudio audio;
  late CorrectionTexts texts;
  late ChapterMatcher matcher;
  late HeardPointStore heard;
  late CorrectionPointStore own;
  const book = 'book-dracula';

  setUp(() {
    w = CompanionLinkWorld.create();
    db = w.db;
    audio = CorrectionAudio()..titles = chapterNames(8);
    texts = CorrectionTexts()..titles = chapterNames(8);
    matcher = ChapterMatcher(
      database: db,
      audio: AudioChapterSource(audio),
      texts: texts,
    );
    heard = HeardPointStore(db);
    own = CorrectionPointStore(db);
  });
  tearDown(() => w.dispose());

  Future<void> linkRow() async {
    await w.addBook('Dracula');
    await db
        .into(db.companionTexts)
        .insert(
          CompanionTextsCompanion.insert(
            id: 'text-1',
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
    await matcher.ensure(book);
  }

  group('mergeAnchors', () {
    TextCorrectionPoint p(int ms, int word, [int created = 0]) =>
        TextCorrectionPoint(
          bookId: 'b',
          audioChapterId: '0',
          audioMs: ms,
          textBlock: 0,
          wordOffset: word,
          createdAt: DateTime.utc(2026).add(Duration(seconds: created)),
        );

    test('without heard points it is the own list itself', () {
      final points = [p(10, 10), p(20, 20)];
      expect(mergeAnchors(points, const []), same(points));
    });

    test('keeps every own point and the heard ones that fit all of them', () {
      final merged = mergeAnchors(
        [p(100, 100), p(200, 200)],
        [
          p(50, 50),
          p(100, 120), // the same moment
          p(150, 100), // the same word
          p(160, 220), // a later word than the later own point
          p(170, 170),
          p(300, 150), // an earlier word than the earlier own point
        ],
      );
      expect(_shape(merged), [(50, 50), (100, 100), (170, 170), (200, 200)]);
    });

    test('of two heard points that contradict each other the newer stays', () {
      expect(
        _shape(mergeAnchors([p(10, 10)], [p(100, 200, 2), p(120, 150, 1)])),
        [(10, 10), (100, 200)],
      );
    });
  });

  group('adding', () {
    setUp(linkRow);

    test(
      'stores, clamps, sorts and keeps the listener\'s table empty',
      () async {
        final out = await _hear(db, book, 2, (20 * _minute, 600));
        expect(out.status, HeardPointStatus.stored);
        await _hear(db, book, 2, (10 * _minute, 300));
        final points = await heard.pointsFor(book, 2);
        expect(_shape(points), [(10 * _minute, 300), (20 * _minute, 600)]);
        expect(points.first.textBlock, 2);
        await _hear(db, book, 3, (99 * _minute, 5000));
        expect(_shape(await heard.pointsFor(book, 3)), [(_duration, 1000)]);
        expect(await own.pointsFor(book, 2), isEmpty);
        expect(await _ownBytes(db), isEmpty);
      },
    );

    test('a point that contradicts an own one is not stored and removes '
        'nothing', () async {
      await _mark(db, book, 2, (10 * _minute, 300));
      await _hear(db, book, 2, (20 * _minute, 600));
      final before = await _ownBytes(db);
      for (final at in [
        (12 * _minute, 250), // later, but an earlier word
        (8 * _minute, 350), // earlier, but a later word
        (10 * _minute, 310), // the same moment
        (12 * _minute, 300), // the same word
        (10 * _minute, 300), // the very same point
      ]) {
        final out = await _hear(db, book, 2, at, second: 1);
        expect(out.status, HeardPointStatus.contradictsOwn, reason: '$at');
        expect(out.undo, isNull);
      }
      expect(await _ownBytes(db), before);
      expect(_shape(await heard.pointsFor(book, 2)), [(20 * _minute, 600)]);
    });

    test('the newer heard point replaces the ones it contradicts', () async {
      await _hear(db, book, 2, (10 * _minute, 300));
      await _hear(db, book, 2, (20 * _minute, 600));
      final out = await _hear(db, book, 2, (15 * _minute, 700), second: 1);
      expect(_shape(out.undo!.replaced), [(20 * _minute, 600)]);
      expect(_shape(await heard.pointsFor(book, 2)), [
        (10 * _minute, 300),
        (15 * _minute, 700),
      ]);
    });

    test('the same place again changes nothing and offers no undo', () async {
      await _hear(db, book, 2, (10 * _minute, 300));
      final before = await db.select(db.textHeardPoints).get();
      final again = await _hear(db, book, 2, (10 * _minute, 300), second: 9);
      expect(again.status, HeardPointStatus.stored);
      expect(again.undo, isNull);
      expect(await db.select(db.textHeardPoints).get(), before);
    });

    test('a new own point removes the heard ones it contradicts, and only '
        'those', () async {
      await _hear(db, book, 2, (5 * _minute, 100));
      await _hear(db, book, 2, (12 * _minute, 400));
      await _hear(db, book, 2, (30 * _minute, 900));
      await _hear(db, book, 3, (12 * _minute, 400));
      await _mark(db, book, 2, (11 * _minute, 500));
      expect(_shape(await heard.pointsFor(book, 2)), [
        (5 * _minute, 100),
        (30 * _minute, 900),
      ]);
      expect(await heard.pointsFor(book, 3), hasLength(1));
      expect(_shape(await own.pointsFor(book, 2)), [(11 * _minute, 500)]);
    });

    test(
      'an own point at the very place of a heard one takes it over',
      () async {
        await _hear(db, book, 2, (12 * _minute, 400));
        await _mark(db, book, 2, (12 * _minute, 400));
        expect(await heard.pointsFor(book, 2), isEmpty);
        expect(await own.pointsFor(book, 2), hasLength(1));
      },
    );

    test('refuses without a link, words or duration', () async {
      Future<HeardPointStatus> add({
        String to = book,
        BlockWordSpace? chapter,
        int durationMs = _duration,
      }) async => (await heard.add(
        bookId: to,
        audioChapter: 0,
        audioMs: 1,
        word: 1,
        chapter: chapter ?? correctionChapter,
        durationMs: durationMs,
      )).status;
      final other = await w.addBook('Carmilla');
      expect(await add(to: other), HeardPointStatus.noText);
      expect(await add(durationMs: 0), HeardPointStatus.noEstimate);
      expect(
        await add(
          chapter: ChapterWordIndex(
            id: 'e',
            totalWords: 0,
            matter: MatterPlacement.body,
            blockStarts: Int32List(0),
          ),
        ),
        HeardPointStatus.noEstimate,
      );
      expect(await _heardRows(db), 0);
    });

    test('keeps at most the limit per chapter, dropping the oldest', () async {
      const cap = CompanionTextLimits.maxCorrectionPointsPerChapter;
      for (var i = 1; i <= cap + 3; i++) {
        await _hear(db, book, 1, (i * 1000, i), second: i);
      }
      final points = await heard.pointsFor(book, 1);
      expect(points, hasLength(cap));
      expect(points.first.wordOffset, 4);
    });
  });

  group('undo', () {
    setUp(linkRow);

    test('removes exactly the added point and brings back what it replaced, '
        'as it was', () async {
      await _mark(db, book, 2, (2 * _minute, 20));
      await _hear(db, book, 2, (10 * _minute, 300));
      await _hear(db, book, 2, (20 * _minute, 600), second: 1);
      await _hear(db, book, 2, (30 * _minute, 650), second: 2);
      final rows = await db.select(db.textHeardPoints).get();
      final ownRows = await _ownBytes(db);
      final out = await _hear(db, book, 2, (15 * _minute, 700), second: 3);
      expect(out.undo!.replaced, hasLength(2));

      expect(await heard.undo(out.undo!), isTrue);

      expect(await db.select(db.textHeardPoints).get(), unorderedEquals(rows));
      expect(await _ownBytes(db), ownRows);
      // A second time there is nothing to take back.
      expect(await heard.undo(out.undo!), isFalse);
      expect(await _heardRows(db), 3);
    });

    test('keeps what was found since, and brings nothing back against '
        'it', () async {
      await _hear(db, book, 2, (20 * _minute, 600));
      final out = await _hear(db, book, 2, (15 * _minute, 700), second: 1);
      await _hear(db, book, 2, (14 * _minute, 650), second: 2);
      expect(await heard.undo(out.undo!), isTrue);
      expect(_shape(await heard.pointsFor(book, 2)), [(14 * _minute, 650)]);
    });

    test(
      'brings nothing back that contradicts an own point made since',
      () async {
        await _hear(db, book, 2, (20 * _minute, 600));
        final out = await _hear(db, book, 2, (15 * _minute, 700), second: 1);
        await _mark(db, book, 2, (10 * _minute, 650));
        final ownRows = await _ownBytes(db);
        expect(await heard.undo(out.undo!), isTrue);
        expect(await heard.pointsFor(book, 2), isEmpty);
        expect(await _ownBytes(db), ownRows);
      },
    );

    test('is over once an own point removed the added one', () async {
      await _hear(db, book, 2, (20 * _minute, 600));
      final out = await _hear(db, book, 2, (15 * _minute, 700), second: 1);
      await _mark(db, book, 2, (16 * _minute, 500));
      expect(await heard.undo(out.undo!), isFalse);
      expect(await heard.pointsFor(book, 2), isEmpty);
    });
  });

  test('property: whatever comes in which order, the own points are what they '
      'would be without listening, and both kinds together stay '
      'increasing', () async {
    final random = Random(501);
    await linkRow();
    for (var run = 0; run < 12; run++) {
      var expected = <TextCorrectionPoint>[];
      HeardPointUndo? undo;
      for (var i = 0; i < 40; i++) {
        final at = (random.nextInt(60) * 1000, 1 + random.nextInt(60));
        final step = random.nextInt(10);
        if (step < 3) {
          final before = expected;
          await _mark(db, book, run % 8, at);
          expected = insertCorrection(
            before,
            TextCorrectionPoint(
              bookId: book,
              audioChapterId: '${run % 8}',
              audioMs: at.$1,
              textBlock: 0,
              wordOffset: at.$2,
              createdAt: DateTime.utc(2026, 12, 27, 9),
            ),
          );
        } else {
          final bytes = await _ownBytes(db);
          if (step == 9 && undo != null) {
            await heard.undo(undo);
            undo = null;
          } else {
            undo = (await _hear(db, book, run % 8, at, second: i)).undo ?? undo;
          }
          expect(await _ownBytes(db), bytes, reason: 'byte for byte');
        }
        final mine = await own.pointsFor(book, run % 8);
        final found = await heard.pointsFor(book, run % 8);
        expect(_shape(mine), _shape(expected));
        // No stored heard point contradicts an own one, so none is left out.
        final merged = mergeAnchors(mine, found).toList();
        expect(merged, hasLength(mine.length + found.length));
        for (var k = 1; k < merged.length; k++) {
          expect(merged[k].audioMs, greaterThan(merged[k - 1].audioMs));
          expect(merged[k].wordOffset, greaterThan(merged[k - 1].wordOffset));
        }
      }
      await own.clearBook(book);
    }
  });

  group('what removes them', () {
    test('a changed match removes those of its chapter only; undoing the '
        'change brings both kinds back', () async {
      await linkRow();
      for (final c in [3, 5]) {
        await _mark(db, book, c, (_minute, 10));
        await _hear(db, book, c, (2 * _minute, 20));
      }
      final before3 = await heard.pointsFor(book, 3);
      final before5 = await heard.pointsFor(book, 5);

      final edit = await matcher.setTextChapter(book, 5, 6);

      expect(await heard.pointsFor(book, 5), isEmpty);
      expect(await heard.pointsFor(book, 3), before3);

      // Found under the match that is taken back: it goes.
      await _hear(db, book, 5, (9 * _minute, 5));
      await matcher.undo(book, edit.undo);
      expect(await heard.pointsFor(book, 5), before5);
      expect(await own.pointsFor(book, 5), hasLength(1));
    });

    test('a re-match removes those of the changed chapters only', () async {
      await linkRow();
      await _hear(db, book, 0, (_minute, 10));
      await _hear(db, book, 7, (_minute, 10));
      audio.titles[7] = 'Epilogue';
      texts.titles[7] = 'Epilogue';
      expect((await matcher.ensure(book)).status, MatchStatus.rematched);
      expect(await heard.pointsFor(book, 0), hasLength(1));
      expect(await heard.pointsFor(book, 7), isEmpty);
    });

    test('a new conversion of the text removes them', () async {
      await linkRow();
      await _hear(db, book, 2, (_minute, 10));
      await db.dropCorrectionPointsOfText('other');
      expect(await _heardRows(db), 1);
      await db.dropCorrectionPointsOfText('text-1');
      expect(await _heardRows(db), 0);
    });

    test('clearing a chapter and a book removes both kinds and counts '
        'both', () async {
      await linkRow();
      await _mark(db, book, 2, (_minute, 10));
      await _hear(db, book, 2, (2 * _minute, 20));
      await _hear(db, book, 2, (3 * _minute, 30));
      await _hear(db, book, 4, (_minute, 10));
      final seen = <Map<int, int>>[];
      final sub = own.watchCounts(book).listen(seen.add);
      addTearDown(sub.cancel);
      await pumpEventQueue();
      expect(seen.last, {2: 3, 4: 1});

      expect(await own.clearChapter(book, 2), 3);
      await pumpEventQueue();
      expect(seen.last, {4: 1});
      expect(await own.clearBook(book), 1);
      await pumpEventQueue();
      expect(seen.last, isEmpty);
      expect(await _heardRows(db), 0);
    });

    Future<(String, CompanionTextLink)> linked() async {
      final id = await w.addBook('Carmilla', chapters: 2);
      w.converter.title = 'The Sample';
      final source = await w.pick('b.epub', w.fixture('sample-book.epub'));
      final out = await w.service.link(source, bookId: id).outcome;
      await _mark(db, id, 1, (_minute, 10));
      await _hear(db, id, 1, (2 * _minute, 20));
      expect(await _heardRows(db), 1);
      return (id, (out as CompanionLinked).link);
    }

    test('unlink with Keep file: gone, also after linking again, while the '
        'own points come back', () async {
      final (id, text) = await linked();
      await w.service.unlink(id, choice: UnlinkChoice.keepFile);
      expect(await _heardRows(db), 0);
      await w.service.linkUnlinkedText(text.id, bookId: id);
      expect(await heard.pointsFor(id, 1), isEmpty);
      expect(await own.pointsFor(id, 1), hasLength(1));
    });

    test('unlink with Delete file', () async {
      final (id, _) = await linked();
      await w.service.unlink(id, choice: UnlinkChoice.deleteFile);
      expect(await _heardRows(db), 0);
    });

    test('another text taking the link', () async {
      final (id, _) = await linked();
      w.converter.title = 'Another';
      final source = await w.pick('c.epub', w.fixture('sample-book.epub'));
      final out = await w.service
          .link(source, bookId: id, replace: true)
          .outcome;
      expect(out, isA<CompanionLinked>(), reason: '$out');
      expect(await _heardRows(db), 0);
    });

    for (final same in [true, false]) {
      test('a missing file added again (same file: $same)', () async {
        final (id, text) = await linked();
        await const IoImportFileSystem().delete(
          '${w.textsDirectory}/${text.id}',
        );
        if (!same) {
          await (db.update(db.companionTexts))
              .write(const CompanionTextsCompanion(sha256: Value('other')));
        }
        final out = await w.service.reattachFile(
          id,
          await w.pick('again.epub', w.fixture('sample-book.epub')),
          acceptDifferent: true,
        );
        expect(out, isA<CompanionReattached>(), reason: '$out');
        // Words of another file are counted differently.
        expect(await _heardRows(db), same ? 1 : 0);
        expect(await own.pointsFor(id, 1), hasLength(1));
      });
    }

    test('deleting the audiobook', () async {
      final (id, _) = await linked();
      final result = await LibraryDeleter(
        repository: DriftLibraryRepository(db),
        resolver: StorageResolver(FixedStorageRoot(w.storage)),
        fileSystem: const IoImportFileSystem(),
        launcher: RecordingBookLauncher([]),
      ).delete(id);
      expect(result, isA<DeleteCompleted>());
      expect(await _heardRows(db), 0);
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

    Map<String, String> entriesOf(List<int> backup) => {
      for (final MapEntry(:key, :value) in readZip(
        Uint8List.fromList(backup),
      ).entries)
        key: value.text,
    };

    test('a backup is the same with and without heard points, and restores the '
        'own ones only', () async {
      await a.book('x');
      await a.insertText('t-x', bookId: 'x');
      await _mark(a.db, 'x', 2, (_minute, 100));
      final without = entriesOf(await a.export());
      await _hear(a.db, 'x', 2, (2 * _minute, 123));
      final backup = await a.export();
      expect(entriesOf(backup), without);
      expect(jsonEncode(entriesOf(backup)), isNot(contains('heard')));

      await b.import(backup, BackupImportMode.replace);
      expect(await CorrectionPointStore(b.db).pointsFor('x', 2), hasLength(1));
      expect(await _heardRows(b.db), 0);
    });

    test(
      'a backup of the version before restores, own points included',
      () async {
        await a.book('x');
        await a.insertText('t-x', bookId: 'x');
        await _mark(a.db, 'x', 2, (_minute, 100));
        final backup = await a.export(schemaVersion: 8);
        expect(
          (jsonDecode(entriesOf(backup)['manifest.json']!)
              as Map)['schemaVersion'],
          8,
        );
        await b.import(backup, BackupImportMode.replace);
        expect(_shape(await CorrectionPointStore(b.db).pointsFor('x', 2)), [
          (_minute, 100),
        ]);
        expect(await _heardRows(b.db), 0);
      },
    );

    test('restoring over a library with heard points removes them with the '
        'books it replaces', () async {
      await a.book('x');
      await a.insertText('t-x', bookId: 'x');
      final backup = await a.export();
      await _hear(a.db, 'x', 2, (2 * _minute, 123));
      await a.import(backup, BackupImportMode.replace);
      expect(await _heardRows(a.db), 0);
    });
  });
}
