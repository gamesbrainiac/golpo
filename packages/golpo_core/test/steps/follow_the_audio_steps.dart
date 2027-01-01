/// Steps of `features/follow-the-audio/` that run without a screen.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../support/backup_test_support.dart';
import '../support/companion_backup_device.dart';
import '../support/map_store_support.dart';
import '../support/map_support.dart';
import 'registry.dart';

/// Registers the follow-the-audio steps.
void registerFollowTheAudioSteps(StepRegistry registry) {
  registry
    ..define('the linked text belongs to another book', (ctx, args) {
      final heard = spoken(madeWords(5000, 1));
      ctx.state['result'] = mapOfOneFile(
        MapBook([('One', paragraphs(madeWords(5000, 2)))]),
        heard,
        heard.last.endMs,
      );
    })
    // The core gives no map and a reason of its own; what Golpo says, and the
    // estimate that stays, are checked with the screens of MAP-302.
    ..define(
      'no map is kept, Golpo says that text and audio do not fit, and the '
      'estimate stays',
      (ctx, args) {
        final result = ctx.state['result']! as MapResult;
        expect(result, isA<MapRefused>());
        expect((result as MapRefused).reason, MapRefusal.otherText);
      },
    )
    ..define(
      'a book is one long file without chapters and its text has chapters',
      (ctx, args) {
        final words = madeWords(12000, 3);
        final book = MapBook([
          for (var c = 0; c < 8; c++)
            (
              'Chapter ${c + 1}',
              paragraphs(words.sublist(c * 1500, (c + 1) * 1500)),
            ),
        ]);
        final heard = withSlips(spoken(words), 20, 4);
        ctx.state['book'] = book;
        ctx.state['result'] = mapOfOneFile(book, heard, 12000 * stepMs);
      },
    )
    ..define('the map leads to the right chapter of the text at every time', (
      ctx,
      args,
    ) {
      final book = ctx.state['book']! as MapBook;
      final map = (ctx.state['result']! as MapFits).map;
      for (var ms = 0; ms < 12000 * stepMs; ms += 500) {
        // Within two words of a border either chapter is right.
        final word = ms ~/ stepMs + 1;
        if ((word + 2) % 1500 < 5) continue;
        final place = map.placeAt(0, ms);
        expect(place.state, MapState.read, reason: '$ms ms');
        expect(
          book.space.locateWord(place.word)!.chapter,
          (word - 1) ~/ 1500,
          reason: '$ms ms',
        );
      }
    })
    ..define('the listener links another text to a book that has a map', (
      ctx,
      args,
    ) async {
      final device = ctx.state['device'] = await _bookWithText();
      final store = ctx.state['store'] = DriftAudioTextMapStore(
        device.db,
        IoHeardWordFiles(heardWordsDirectory().path),
      );
      // The listener marked a place, and the map did not touch it.
      await _mark(device.db, 300);
      final basis = (await store.basisOf('x'))!;
      await store.keepHeard(basis, minuteOf(0, 0));
      await store.keepMap(
        basis,
        BookAudioMap([evenMap(1, 500, durationMs: 60000)]),
        done: {0},
      );
      expect(await store.watchMap('x', textWords: 1000).first, isNotNull);
      expect((await _estimate(device.db)).at(30000)!.word, 300);

      final outcome = await device.service
          .link(
            await device.pick('o.txt', utf8.encode('Another text.\n')),
            bookId: 'x',
            replace: true,
          )
          .outcome;
      expect(outcome, isA<CompanionLinked>());
    })
    // A point is a word of one text, so those of the old text went with it, as
    // ever since there are points; the listener's points in the new one count.
    ..define(
      "the old map is gone and the estimate uses the listener's own points "
      'again',
      (ctx, args) async {
        final db = (ctx.state['device']! as CompanionBackupDevice).db;
        final store = ctx.state['store']! as AudioTextMapStore;
        expect(await store.watchMap('x', textWords: 1000).first, isNull);
        expect(await db.select(db.audioTextMaps).get(), isEmpty);
        expect((await _estimate(db)).kind, EstimateKind.proportional);
        await _mark(db, 700);
        final estimate = await _estimate(db);
        expect(estimate.kind, EstimateKind.corrected);
        expect(estimate.at(30000)!.word, 700);
      },
    )
    ..define('the listener exports the library while a map is half done', (
      ctx,
      args,
    ) async {
      final device = await _bookWithText();
      final files = heardWordsDirectory();
      final store = DriftAudioTextMapStore(
        device.db,
        IoHeardWordFiles(files.path),
      );
      final basis = (await store.basisOf('x'))!;
      await store.keepHeard(
        basis,
        HeardPiece(
          file: 0,
          fromMs: 0,
          toMs: 20000,
          words: spoken(['Quillfeather', 'whispered']),
        ),
      );
      await store.keepMap(
        basis,
        BookAudioMap([evenMap(1, 50, durationMs: 60000, untilMs: 20000)]),
      );
      expect((await store.status('x')).state, BookMapState.inPart);
      // Both are kept in plain bytes, so they would be seen; the words not in
      // the database, which the device's own backup copies.
      final db = device.db;
      final MapEntry(key: name, value: words) = filesIn(files).entries.single;
      final map = (await db.select(db.audioTextMaps).getSingle()).body!;
      expect(latin1.decode(words), contains('Quillfeather'));
      ctx.state['name'] = name;
      ctx.state['map'] = map;
      ctx.state['backup'] = await device.export();
    })
    ..define('the backup holds neither the map nor words that were heard', (
      ctx,
      args,
    ) {
      final map = ctx.state['map']! as Uint8List;
      final backup = ctx.state['backup']! as List<int>;
      final entries = readZip(Uint8List.fromList(backup));
      expect(entries.keys, contains('sections/library.json'));
      for (final (name, bytes) in [
        ('the file itself', latin1.decode(backup)),
        for (final e in entries.values) (e.name, latin1.decode(e.bytes)),
      ]) {
        for (final held in [
          'Quillfeather',
          'whispered',
          base64Encode(utf8.encode('Quillfeather')).substring(0, 12),
          latin1.decode(map),
          base64Encode(map),
          'GATM',
          'GHWD',
          'GHWF',
          ctx.state['name']! as String,
          'audio_text_map',
          'heard_file',
        ]) {
          expect(bytes, isNot(contains(held)), reason: '$held in $name');
        }
      }
    });
}

/// Book "x" with one file of a minute and a linked text.
Future<CompanionBackupDevice> _bookWithText() async {
  final device = CompanionBackupDevice();
  addTearDown(device.close);
  await device.book('x');
  await device.link('x');
  return device;
}

final _chapter = ChapterWordIndex(
  id: 'c',
  totalWords: 1000,
  matter: MatterPlacement.body,
  blockStarts: Int32List.fromList([for (var i = 0; i < 100; i++) i * 10]),
);

/// The listener says that [word] is read half a minute into the chapter.
Future<void> _mark(LibraryDatabase db, int word) async {
  await CorrectionPointStore(db).add(
    bookId: 'x',
    audioChapter: 0,
    audioMs: 30000,
    word: word,
    chapter: _chapter,
    durationMs: 60000,
  );
}

Future<ChapterEstimate> _estimate(LibraryDatabase db) =>
    ChapterEstimateSource(db).estimate(
      bookId: 'x',
      audioChapter: 0,
      index: WordIndex(converterVersion: 1, chapters: [_chapter]),
      origin: AudioChapterOrigin.metadata,
      durationMs: 60000,
      textChapter: 0,
    );
