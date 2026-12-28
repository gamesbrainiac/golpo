/// Steps of "The same audiobook twice in one book" (SRD-421).
library;

import 'package:drift/drift.dart' show Value;
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/book_copies_world.dart';
import 'registry.dart';

final _worlds = Expando<CopiesWorld>();
final _found = Expando<List<BookCopies?>>();
final _books = Expando<List<BookDetails>>();
final _results = Expando<KeepCopyResult>();

Future<CopiesWorld> _world(ScenarioContext ctx) async {
  final w = await CopiesWorld.create();
  addTearDown(w.close);
  return _worlds[ctx] = w;
}

Future<void> _placeInSecondCopy(CopiesWorld w) async {
  final at = (await w.copies()).copies[1].chapters[4].startMs + 90000;
  await w.progress.setPosition(w.bookId, at);
  await w.progress.flush();
  await w.bookmarks.insert(
    bookId: w.bookId,
    positionMs: at,
    createdAt: DateTime.utc(2026),
    kind: BookmarkKind.manual,
  );
}

Future<int> _wanted(CopiesWorld w) async =>
    (await w.details()).chapters[4].startMs + 90000;

/// Registers the SRD-421 steps.
void registerDownloadsCopiesSteps(StepRegistry registry) {
  registry
    ..define('a book of two M4B files with the same 113 chapters', (ctx, _) {
      _books[ctx] = [detailsOf(seenFiles())];
    })
    ..define(
      'a book of one file with 12 chapters and 12 files with the same titles '
      'and lengths',
      (ctx, _) {
        final lengths = shortLengths(12);
        _books[ctx] = [
          detailsOf([
            CopyFile('book.m4b', lengths),
            for (var i = 0; i < 12; i++)
              CopyFile('$i.mp3', [lengths[i]], titles: ['Chapter ${i + 1}']),
          ]),
        ];
      },
    )
    ..define('books that only look like two copies', (ctx, _) {
      final lengths = shortLengths(20);
      final equal = [for (var i = 0; i < 20; i++) 600000];
      final blank = [for (var i = 0; i < 20; i++) ''];
      _books[ctx] = [
        // Two real halves of alike length.
        detailsOf([
          CopyFile('a.m4b', lengths),
          CopyFile(
            'b.m4b',
            lengths,
            titles: [for (var i = 21; i <= 40; i++) 'Chapter $i'],
          ),
        ]),
        // A series, every book counting from "Chapter 1".
        detailsOf([
          for (var n = 0; n < 3; n++)
            CopyFile('$n.m4b', [for (final l in lengths) l + n * 5000]),
        ]),
        // Files that each count from "Chapter 1", with other lengths.
        detailsOf([
          CopyFile('a.m4b', lengths),
          CopyFile('b.m4b', lengths.reversed.toList()),
        ]),
        // Equal pieces.
        detailsOf([CopyFile('a.m4b', equal), CopyFile('b.m4b', equal)]),
        // No titles.
        detailsOf([
          CopyFile('a.m4b', lengths, titles: blank),
          CopyFile('b.m4b', lengths, titles: blank),
        ]),
      ];
    })
    ..define('the book is checked for copies', (ctx, _) {
      _found[ctx] = [for (final b in _books[ctx]!) findBookCopies(b)];
    })
    ..define('each of them is checked for copies', (ctx, _) {
      _found[ctx] = [for (final b in _books[ctx]!) findBookCopies(b)];
    })
    ..define('two copies are found with their format, size and length', (
      ctx,
      _,
    ) {
      expect(
        [
          for (final c in _found[ctx]!.single!.copies)
            (c.format, c.sizeBytes, c.durationMs),
        ],
        [
          ('M4B', SeenCopies.firstBytes, SeenCopies.firstMs),
          ('M4B', SeenCopies.secondBytes, SeenCopies.secondMs),
        ],
      );
    })
    ..define('two copies are found', (ctx, _) {
      expect(_found[ctx]!.single!.copies, hasLength(2));
    })
    ..define('no copies are found', (ctx, _) {
      expect(_found[ctx], everyElement(isNull));
    })
    ..define('a stored book that holds the same audiobook twice', (
      ctx,
      _,
    ) async {
      await (await _world(ctx)).addTwice();
    })
    ..define('a linked book that holds the same audiobook twice', (
      ctx,
      _,
    ) async {
      await (await _world(ctx)).addTwiceLinked();
    })
    ..define(
      'the place and a bookmark are 90 seconds into chapter 5 of the second '
      'copy',
      (ctx, _) => _placeInSecondCopy(_worlds[ctx]!),
    )
    ..define(
      'the book is playing 90 seconds into chapter 5 of the second copy',
      (ctx, _) async {
        final w = _worlds[ctx]!;
        await _placeInSecondCopy(w);
        await w.launcher.open(w.bookId);
        expect(w.engine.state.status, PlaybackStatus.playing);
      },
    )
    ..define(
      'chapter 3 is matched by hand in the second copy and automatically in '
      'the first',
      (ctx, _) async {
        final w = _worlds[ctx]!;
        await w.linkText();
        for (final (audio, text, origin) in [
          (2, 1, 'auto'),
          (10, 7, 'manual'),
        ]) {
          await w.db
              .into(w.db.textChapterMatches)
              .insert(
                TextChapterMatchesCompanion.insert(
                  bookId: w.bookId,
                  audioChapterIndex: audio,
                  textChapterIndex: Value(text),
                  origin: origin,
                  confidence: 1,
                ),
              );
        }
      },
    )
    ..define(
      'the book came from a finished download of two files',
      (ctx, _) => _worlds[ctx]!.addDownload(DownloadEntryState.finished),
    )
    ..define('the file of the first copy is missing', (ctx, _) {
      final w = _worlds[ctx]!;
      return w.mem.delete(CopiesWorld.pathOf(w.bookId, 'a.m4b'));
    })
    ..define('the listener keeps the first copy', (ctx, _) async {
      _results[ctx] = await _worlds[ctx]!.keep(0);
    })
    ..define('the app is killed at each step of removing the second copy', (
      ctx,
      _,
    ) async {
      final w = _worlds[ctx]!;
      final before = await w.dump();
      for (final step in [
        'positions-moved',
        'matches-merged',
        'copies-removed',
        'book-written',
      ]) {
        await w.keep(0, by: w.keeper(failAt: step));
        await w.keeper().sweep();
        expect(await w.dump(), before, reason: step);
        expect(w.exists('a.m4b') && w.exists('b.m4b'), isTrue);
      }
      // Killed after the commit: the files are still there.
      await w.keep(0);
      w.mem.addGeneratedFile(CopiesWorld.pathOf(w.bookId, 'b.m4b'), 301);
      await DriftSettingsStore(w.db)
          .setString(BookCopyKeeper.removedKey(w.bookId), '["b.m4b"]');
    })
    ..define('the next start shows both copies unchanged or one clean copy', (
      ctx,
      _,
    ) async {
      final w = _worlds[ctx]!;
      await w.keeper().sweep();
      expect((await w.details()).files, hasLength(1));
      expect((await w.details()).chapters, hasLength(8));
      expect(w.exists('a.m4b'), isTrue);
      expect(w.exists('b.m4b'), isFalse);
    })
    ..define(
      'the place and the bookmark are 90 seconds into chapter 5 of the kept '
      'copy',
      (ctx, _) async {
        final w = _worlds[ctx]!;
        final want = await _wanted(w);
        expect((await w.progress.getProgress(w.bookId))!.positionMs, want);
        expect((await w.bookmarks.list(w.bookId)).single.positionMs, want);
      },
    )
    ..define('playback goes on 90 seconds into chapter 5 of the kept copy', (
      ctx,
      _,
    ) async {
      final w = _worlds[ctx]!;
      expect(w.engine.state.status, PlaybackStatus.playing);
      expect(w.engine.state.position.inMilliseconds, await _wanted(w));
    })
    ..define('chapter 3 keeps the match made by hand', (ctx, _) async {
      final w = _worlds[ctx]!;
      final row = (await ChapterMatchStore(w.db).read(w.bookId))!.rows
          .singleWhere((r) => r.audio == 2);
      expect((row.text, row.manual), (7, true));
    })
    ..define('the second file has left the book and is still on the device', (
      ctx,
      _,
    ) async {
      final w = _worlds[ctx]!;
      expect((await w.details()).files.single.link!.displayName, 'a.m4b');
      expect(w.documents.hasDocument('content://docs/b.m4b'), isTrue);
    })
    ..define('the finished download lists one file', (ctx, _) async {
      final w = _worlds[ctx]!;
      final files = await DriftDownloadStore(
        w.db,
        clock: w.clock,
      ).files('entry');
      expect([for (final f in files) (f.ordinal, f.sizeBytes)], [(0, 300)]);
    })
    ..define('nothing is removed because a kept file is missing', (
      ctx,
      _,
    ) async {
      final w = _worlds[ctx]!;
      expect(
        (_results[ctx]! as KeepCopyRefused).reason,
        KeepCopyRefusal.keptFileMissing,
      );
      expect((await w.details()).files, hasLength(2));
      expect(w.exists('b.m4b'), isTrue);
    });
}
