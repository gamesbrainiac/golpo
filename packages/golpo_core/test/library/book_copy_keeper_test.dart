@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../support/book_copies_world.dart';
import '../support/delete_test_world.dart' show DeleteTestFileSystem;
import '../support/map_store_support.dart';

void main() {
  late CopiesWorld w;

  setUp(() async => w = await CopiesWorld.create());
  tearDown(() => w.close());

  /// The start of chapter [n] (from 1) of copy [copy] in the book of now.
  Future<int> startOf(int copy, int n) async =>
      (await w.copies()).copies[copy].chapters[n - 1].startMs;

  Future<int> place() async =>
      (await w.progress.getProgress(w.bookId))!.positionMs;

  Future<void> expectClean({required int kept}) async {
    final d = await w.details();
    expect([for (final f in d.files) f.index], [0]);
    expect(d.files.single.relativePath, kept == 0 ? 'a.m4b' : 'b.m4b');
    expect(
      [for (final c in d.chapters) c.index],
      [for (var i = 0; i < 8; i++) i],
    );
    expect(d.chapters.first.startMs, 0);
    expect(d.chapters.last.endMs, d.files.single.durationMs);
    expect(w.exists('a.m4b'), kept == 0);
    expect(w.exists('b.m4b'), kept == 1);
    expect(findBookCopies(d), isNull);
    expect(await w.keeper().findUndecided(), isEmpty);
    expect(
      await DriftSettingsStore(w.db).readAll(),
      isNot(contains(BookCopyKeeper.removedKey(w.bookId))),
    );
  }

  test('the maps between audio and text are made again', () async {
    await w.addTwice();
    await w.linkText();
    final words = heardWordsDirectory();
    final store = DriftAudioTextMapStore(w.db, IoHeardWordFiles(words.path));
    final basis = (await store.basisOf(w.bookId))!;
    final durations = basis.fileDurationsMs;
    await store.keepHeard(basis, minuteOf(1, 0));
    await store.keepMap(
      basis,
      BookAudioMap([
        evenMap(1, 900, durationMs: durations[0]),
        evenMap(901, 950, durationMs: durations[1], untilMs: 60000),
      ]),
      done: {0},
    );
    expect(await w.keep(0), isA<KeepCopyDone>());
    expect((await store.status(w.bookId)).state, BookMapState.notBegun);
    await store.cleanUp();
    expect(filesIn(words), isEmpty);
  });

  for (final kept in [0, 1]) {
    test('keeping copy $kept leaves one clean copy', () async {
      await w.addTwice();
      final r = await w.keep(kept);
      expect(r, isA<KeepCopyDone>());
      expect((r as KeepCopyDone).freedBytes, kept == 0 ? 301 : 300);
      expect(r.leftovers, 0);
      await expectClean(kept: kept);
      final hash = (await w.details()).book.contentHash;
      expect(hash, startsWith('v1:${kept == 0 ? 300 : 301}:'));
    });

    test('place and bookmarks go to the same time in copy $kept', () async {
      await w.addTwice();
      final other = 1 - kept;
      final at = await startOf(other, 5) + 90000;
      final own = await startOf(kept, 2) + 1000;
      await w.progress.setPosition(w.bookId, at);
      await w.progress.flush();
      for (final ms in [at, own]) {
        await w.bookmarks.insert(
          bookId: w.bookId,
          positionMs: ms,
          createdAt: DateTime.utc(2026),
          kind: BookmarkKind.manual,
          note: '$ms',
        );
      }
      await w.keep(kept);
      final chapters = (await w.details()).chapters;
      expect(await place(), chapters[4].startMs + 90000);
      expect(
        {
          for (final b in await w.bookmarks.list(w.bookId))
            b.note: b.positionMs,
        },
        {
          '$at': chapters[4].startMs + 90000,
          '$own': chapters[1].startMs + 1000,
        },
      );
    });
  }

  test('what was played of either copy was played of the kept one', () async {
    await w.addTwice();
    final second = await startOf(1, 3);
    await w.progress.setPosition(
      w.bookId,
      second,
      played: [
        PlayedSpan(await startOf(0, 1), await startOf(0, 2)),
        PlayedSpan(await startOf(1, 2), second + 60000),
      ],
    );
    await w.progress.flush();
    await w.keep(0);
    final chapters = (await w.details()).chapters;
    final played = await w.progress.playedSpans(w.bookId);
    expect(played, hasLength(1));
    expect(played.single.startMs, 0);
    expect(played.single.endMs, chapters[2].startMs + 60000);
  });

  test('a finished book stays finished, with its place from before', () async {
    await w.addTwice();
    await w.progress.setPosition(w.bookId, await startOf(1, 3));
    await w.progress.markFinished(w.bookId);
    await w.keep(0);
    final p = (await w.progress.getProgress(w.bookId))!;
    final d = await w.details();
    expect(p.finished, isTrue);
    expect(p.positionMs, d.files.single.durationMs);
    expect(p.positionBeforeFinishMs, d.chapters[2].startMs);
  });

  test('one of three copies, and a folder of files', () async {
    final lengths = shortLengths();
    await w.add([
      CopyFile('a.m4b', lengths, sizeBytes: 10),
      for (var i = 0; i < 8; i++)
        CopyFile('$i.mp3', [lengths[i]], titles: ['Chapter ${i + 1}']),
      CopyFile('c.m4b', lengths, sizeBytes: 10),
    ]);
    final r = await w.keep(1);
    expect((r as KeepCopyDone).freedBytes, 20);
    final d = await w.details();
    expect([for (final f in d.files) f.index], [for (var i = 0; i < 8; i++) i]);
    expect([for (final f in d.files) f.relativePath].first, '0.mp3');
    expect(w.exists('a.m4b') || w.exists('c.m4b'), isFalse);
    expect(w.exists('7.mp3'), isTrue);
  });

  group('the text', () {
    MatchRow row(int audio, int? text, {bool manual = false}) => MatchRow(
      audio: audio,
      text: text,
      confidence: 1,
      uncertain: false,
      manual: manual,
    );

    Future<void> store(List<MatchRow> rows) async {
      await w.linkText();
      final titles = [for (final c in (await w.details()).chapters) c.title];
      await ChapterMatchStore(w.db).write(
        w.bookId,
        rows,
        MatchMeta(
          fingerprint: 'old',
          textId: 'text',
          orderOnly: false,
          noChapters: false,
          overLimit: false,
          audioTitles: titles,
          textTitles: [for (var i = 0; i < 9; i++) 'Text $i'],
        ),
      );
    }

    Future<Map<int, (int?, bool)>> matches() async => {
      for (final r in (await ChapterMatchStore(w.db).read(w.bookId))!.rows)
        r.audio: (r.text, r.manual),
    };

    test('the half without matches gets those of the other half', () async {
      await w.addTwice();
      await store([
        for (var i = 0; i < 8; i++) row(i, i),
        for (var i = 8; i < 16; i++) row(i, null),
      ]);
      await w.keep(1);
      expect(await matches(), {for (var i = 0; i < 8; i++) i: (i, false)});
      final meta = (await ChapterMatchStore(w.db).read(w.bookId))!.meta!;
      expect(meta.fingerprint, isEmpty);
      expect(meta.audioTitles, hasLength(8));
    });

    test(
      'a match by hand wins, "No match" by hand only over nothing',
      () async {
        await w.addTwice();
        await store([
          for (var i = 0; i < 8; i++) row(i, i, manual: i == 5),
          for (var i = 8; i < 16; i++)
            switch (i) {
              10 => row(i, 8, manual: true),
              12 => row(i, null, manual: true),
              13 => row(i, null, manual: true),
              _ => row(i, null),
            },
        ]);
        await w.keep(0);
        final m = await matches();
        expect(m[2], (8, true));
        expect(m[4], (null, true));
        expect(m[5], (5, true));
        expect(m[0], (0, false));
      },
    );

    test('the matcher matches again and keeps the row made by hand', () async {
      await w.addTwice();
      await store([
        for (var i = 0; i < 8; i++) row(i, null),
        for (var i = 8; i < 16; i++)
          row(i, i == 10 ? 3 : null, manual: i == 10),
      ]);
      await w.keep(0);
      final result = await ChapterMatcher(
        database: w.db,
        audio: AudioChapterSource(LibraryAudioChapterLibrary(w.repo)),
        texts: _Titles([for (var i = 1; i < 10; i++) 'Chapter $i']),
      ).ensure(w.bookId);
      expect(result.status, MatchStatus.rematched);
      expect(result.dropped, isEmpty);
      expect(result.snapshot!.rows, hasLength(8));
      expect(result.snapshot!.rows[2].text, 3);
      expect(result.snapshot!.rows[2].manual, isTrue);
    });

    test('points of both kinds follow their chapter', () async {
      await w.addTwice();
      await store([
        for (var i = 0; i < 8; i++) row(i, null),
        for (var i = 8; i < 16; i++) row(i, i - 8),
      ]);
      Future<void> point(int chapter, int ms, int word, int second) => w.db
          .into(w.db.textCorrectionPoints)
          .insert(
            TextCorrectionPointsCompanion.insert(
              bookId: w.bookId,
              audioChapterId: '$chapter',
              audioMs: ms,
              textBlock: 0,
              wordOffset: word,
              createdAt: DateTime.utc(2026, 1, 1, 0, 0, second),
            ),
          );
      Future<void> heard(int chapter, int ms, int word) => w.db
          .into(w.db.textHeardPoints)
          .insert(
            TextHeardPointsCompanion.insert(
              bookId: w.bookId,
              audioChapterId: '$chapter',
              audioMs: ms,
              textBlock: 0,
              wordOffset: word,
              createdAt: DateTime.utc(2026),
            ),
          );
      await point(10, 60000, 100, 1);
      await point(2, 5000, 7, 2); // for a chapter without that text
      await heard(10, 90000, 150);
      await heard(10, 30000, 120); // contradicts the listener's point
      await w.keep(0);
      final own = await CorrectionPointStore(w.db).pointsFor(w.bookId, 2);
      expect([for (final p in own) (p.audioMs, p.wordOffset)], [(60000, 100)]);
      final found = await HeardPointStore(w.db).pointsFor(w.bookId, 2);
      expect([for (final p in found) p.audioMs], [90000]);
      expect(await CorrectionPointStore(w.db).pointsFor(w.bookId, 10), isEmpty);
    });
  });

  group('a kill in the middle', () {
    for (final step in [
      'positions-moved',
      'matches-merged',
      'copies-removed',
      'book-written',
    ]) {
      test('at $step leaves both copies unchanged', () async {
        await w.addTwice();
        await w.progress.setPosition(w.bookId, await startOf(1, 5));
        await w.progress.flush();
        final before = await w.dump();
        final r = await w.keep(0, by: w.keeper(failAt: step));
        expect((r as KeepCopyRefused).reason, KeepCopyRefusal.failed);
        expect(await w.dump(), before);
        expect(w.exists('a.m4b') && w.exists('b.m4b'), isTrue);
        await w.keeper().sweep();
        expect(w.exists('b.m4b'), isTrue);
      });
    }

    test('after the commit: the next start deletes the files', () async {
      await w.addTwice();
      final stuck = DeleteTestFileSystem(w.mem)
        ..failDeleteContaining.add('b.m4b');
      final r = await w.keep(0, by: w.keeper(fileSystem: stuck));
      expect((r as KeepCopyDone).leftovers, 1);
      expect(r.freedBytes, 0);
      expect(w.exists('b.m4b'), isTrue);
      expect(findBookCopies(await w.details()), isNull);
      await w.keeper().sweep();
      await expectClean(kept: 0);
    });

    test('the sweep never deletes a file of the book or outside it', () async {
      final book = await w.addTwice();
      w.mem.addFile('${CopiesWorld.root}/Books/other/x.m4b', [1]);
      await DriftSettingsStore(w.db).setString(
        BookCopyKeeper.removedKey(book.id),
        '["a.m4b","./b.m4b","../other/x.m4b","/data/Books/other/x.m4b"]',
      );
      await w.keeper().sweep();
      expect(w.exists('a.m4b') && w.exists('b.m4b'), isTrue);
      expect(
        w.mem.lengthOf('${CopiesWorld.root}/Books/other/x.m4b'),
        isNotNull,
      );
    });
  });

  test('linked files leave the book and stay on the device', () async {
    await w.addTwiceLinked();
    expect((await w.copies()).freedBytes(0), 0);
    final r = await w.keep(0);
    expect((r as KeepCopyDone).freedBytes, 0);
    expect((await w.details()).files.single.link!.displayName, 'a.m4b');
    expect(w.documents.hasDocument('content://docs/b.m4b'), isTrue);
    expect(
      [for (final g in await w.documents.persistedGrants()) g.uri],
      ['content://docs/a.m4b'],
    );
  });

  group('the player', () {
    test('goes on at the same time in the kept copy', () async {
      await w.addTwice();
      final at = await startOf(1, 5) + 90000;
      await w.progress.setPosition(w.bookId, at);
      await w.launcher.open(w.bookId);
      expect(w.engine.state.status, PlaybackStatus.playing);
      await w.keep(0);
      final want = (await w.details()).chapters[4].startMs + 90000;
      expect(w.engine.state.status, PlaybackStatus.playing);
      expect(w.engine.state.position.inMilliseconds, want);
      expect(w.engine.state.book!.files, hasLength(1));
      await w.engine.pause();
      expect(await place(), want);
    });

    test('a paused book stays paused, another book is left alone', () async {
      await w.addTwice();
      await w.launcher.open(w.bookId);
      await w.engine.pause();
      await w.keep(1);
      expect(w.engine.state.bookId, w.bookId);
      expect(w.engine.state.status, isNot(PlaybackStatus.playing));

      final playing = w.bookId;
      await w.launcher.open(playing);
      await w.addTwice();
      await w.keep(0);
      expect(w.engine.state.bookId, playing);
      expect(w.engine.state.status, PlaybackStatus.playing);
    });

    test('a failed change gives the book back unchanged', () async {
      await w.addTwice();
      final at = await startOf(1, 2);
      await w.progress.setPosition(w.bookId, at);
      await w.launcher.open(w.bookId);
      await w.keep(0, by: w.keeper(failAt: 'copies-removed'));
      expect(w.engine.state.status, PlaybackStatus.playing);
      expect(w.engine.state.position.inMilliseconds, at);
      expect(w.engine.state.book!.files, hasLength(2));
    });
  });

  group('refused, and nothing changed', () {
    Future<void> expectRefused(
      KeepCopyRefusal reason,
      Future<KeepCopyResult> Function() act,
    ) async {
      final before = await w.dump();
      expect(((await act()) as KeepCopyRefused).reason, reason);
      expect(await w.dump(), before);
    }

    test('when a kept file is missing or cut short', () async {
      await w.addTwice();
      await w.mem.delete(CopiesWorld.pathOf(w.bookId, 'a.m4b'));
      await expectRefused(KeepCopyRefusal.keptFileMissing, () => w.keep(0));
      w.mem.addFile(CopiesWorld.pathOf(w.bookId, 'a.m4b'), [1]);
      await expectRefused(KeepCopyRefusal.keptFileMissing, () => w.keep(0));
      expect(w.exists('b.m4b'), isTrue);
    });

    test('when the book changed or went since the question', () async {
      await w.addTwice();
      final asked = await w.copies();
      final id = w.bookId;
      await w.add([CopyFile('x.m4b', shortLengths())]);
      final other = w.bookId;
      await expectRefused(
        KeepCopyRefusal.changed,
        () => w.keeper().keepOnly(other, asked, kept: 0),
      );
      await w.repo.delete(id);
      await expectRefused(
        KeepCopyRefusal.notFound,
        () => w.keeper().keepOnly(id, asked, kept: 0),
      );
    });

    test('while the book is still being downloaded', () async {
      await w.addTwice();
      await w.addDownload(DownloadEntryState.active);
      await expectRefused(KeepCopyRefusal.downloading, () => w.keep(0));
    });
  });

  test('a finished download lists only the files that are left', () async {
    await w.addTwice();
    await w.addDownload(DownloadEntryState.finished);
    await w.keep(1);
    final files = await DriftDownloadStore(w.db, clock: w.clock).files('entry');
    expect([for (final f in files) (f.ordinal, f.sizeBytes)], [(0, 301)]);
  });

  group('the question', () {
    test(
      'is asked once: "Keep both" is remembered until files change',
      () async {
        await w.addTwice();
        final keeper = w.keeper();
        final seen = <Set<String>>[];
        final sub = keeper.watchUndecided().listen(
          (m) => seen.add({...m.keys}),
        );
        await pumpEventQueue();
        expect(seen.last, {w.bookId});
        await keeper.keepAll(w.bookId, await w.copies());
        await pumpEventQueue();
        expect(seen.last, isEmpty);
        expect(await w.keeper().findUndecided(), isEmpty);
        expect(w.exists('a.m4b') && w.exists('b.m4b'), isTrue);

        // A book that arrives later is found without asking again.
        final first = w.bookId;
        await w.addTwice();
        await pumpEventQueue();
        expect(seen.last, {w.bookId});

        final (files, chapters) = partsOf([
          CopyFile('c.m4b', shortLengths()),
          CopyFile('d.m4b', shortLengths()),
        ]);
        await w.repo.replaceBookContent(
          first,
          contentHash: 'x',
          files: files,
          chapters: chapters,
        );
        await pumpEventQueue();
        expect(seen.last, {first, w.bookId});
        await sub.cancel();
        await keeper.dispose();
      },
    );

    test('the answer goes with the book', () async {
      await w.addTwice();
      await w.keeper().keepAll(w.bookId, await w.copies());
      await w.repo.delete(w.bookId);
      expect(
        await DriftSettingsStore(w.db).readAll(),
        isNot(contains(BookCopyKeeper.decisionKey(w.bookId))),
      );
    });

    test('books without copies are not even read', () async {
      await w.add([
        CopyFile(
          'a.m4b',
          shortLengths(),
          titles: [for (var i = 0; i < 8; i++) 'One $i'],
        ),
        CopyFile(
          'b.m4b',
          shortLengths(),
          titles: [for (var i = 0; i < 8; i++) 'Two $i'],
        ),
      ]);
      expect(await w.keeper().findUndecided(), isEmpty);
    });
  });
}

final class _Titles implements TextChapterTitles {
  const _Titles(this.titles);
  final List<String> titles;

  @override
  Future<List<String>?> titlesOf(String textId) async => titles;
}
