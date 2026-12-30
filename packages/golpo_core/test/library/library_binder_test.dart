import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:test/test.dart';

import '../support/book_metadata_support.dart';

void main() {
  late Directory dir;
  late LibraryFeatureRegistry features;
  late LibraryDatabase db;
  late DriftLibraryRepository repo;
  late DriftProgressStore progress;
  late DriftBookmarkStore bookmarks;
  late LibraryBinder binder;
  var playing = <String>{};
  final clockNow = DateTime(2026, 12, 19, 10);

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('golpo_bind_');
    features = LibraryFeatureRegistry()..register(playbackLibraryFeature());
    db = openLibraryDatabase(
      '${dir.path}/library.sqlite',
      features: features,
      executor: NativeDatabase.new,
    );
    repo = DriftLibraryRepository(db, features: features);
    progress = DriftProgressStore(db, clock: () => clockNow);
    bookmarks = DriftBookmarkStore(db);
    playing = {};
    binder = LibraryBinder(
      db,
      features: features,
      playingBookIds: () => playing,
    );
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  NewBookFile linked(String name, {int durationMs = 1000}) => NewBookFile(
    relativePath: name,
    durationMs: durationMs,
    link: LinkedLocation(
      documentUri: 'content://doc/$name',
      grantUri: 'content://doc/$name',
      displayName: name,
      modifiedAt: DateTime.fromMillisecondsSinceEpoch(1000),
    ),
  );

  Future<LibraryBook> add(
    String title, {
    String? author,
    String? cover,
    int durationMs = 1000,
    List<NewBookChapter> chapters = const [],
    String? parentId,
  }) => repo.createBook(
    NewBook(
      title: title,
      author: author,
      coverPath: cover,
      parentId: parentId,
      files: [linked('$title.mp3', durationMs: durationMs)],
      chapters: chapters,
    ),
  );

  Future<List<String>> titles([String? parent]) async => [
    for (final i in await repo.listChildren(parent)) i.title,
  ];

  group('bind', () {
    test(
      'parts follow the given order and title defaults to the first',
      () async {
        final a = await add('Part A', author: 'Ann', cover: 'Covers/a.jpg');
        final b = await add('Part B', author: 'Bob');
        final c = await add('Part C');
        expect(await binder.proposedTitle([a.id, b.id]), 'Part A');
        final r = await binder.bind([c.id, a.id, b.id]);
        expect(r.isDone, isTrue);
        expect(r.book!.title, 'Part C');
        expect(await titles(), ['Part C']);
        final d = (await repo.getBook(r.book!.id))!;
        expect(
          [for (final f in d.files) f.relativePath],
          ['Part C.mp3', 'Part A.mp3', 'Part B.mp3'],
        );
        expect(d.book.author, 'Ann');
        expect(d.book.coverPath, 'Covers/a.jpg');
        expect(d.files.map((f) => f.durationMs).fold(0, (x, y) => x + y), 3000);
      },
    );

    test('explicit title; blank or long title refused', () async {
      final a = await add('A');
      final b = await add('B');
      expect(
        (await binder.bind([a.id, b.id], title: '   ')).refusal,
        BindRefusal.invalidTitle,
      );
      expect(
        (await binder.bind([a.id, b.id], title: ' Saga ')).book!.title,
        'Saga',
      );
    });

    test('takes the first book place and closes up the folders', () async {
      final x = await add('X');
      final a = await add('A');
      final y = await add('Y');
      final b = await add('B');
      final r = await binder.bind([a.id, b.id], title: 'AB');
      expect(await titles(), ['X', 'AB', 'Y']);
      expect(
        [for (final i in await repo.listChildren(null)) i.sortOrder],
        [0, 1, 2],
      );
      expect(r.book!.parentId, isNull);
      expect(x.id, isNot(r.book!.id));
      expect(y.id, isNot(r.book!.id));
    });

    test('chapters are shifted onto the bound timeline', () async {
      final a = await add(
        'A',
        durationMs: 1000,
        chapters: const [NewBookChapter(title: 'a1', startMs: 0, endMs: 1000)],
      );
      final b = await add(
        'B',
        durationMs: 2000,
        chapters: const [
          NewBookChapter(title: 'b1', startMs: 0, endMs: 500),
          NewBookChapter(title: 'b2', startMs: 500, endMs: 2000),
        ],
      );
      final r = await binder.bind([a.id, b.id]);
      final d = (await repo.getBook(r.book!.id))!;
      expect(
        [for (final c in d.chapters) (c.title, c.startMs, c.endMs)],
        [('a1', 0, 1000), ('b1', 1000, 1500), ('b2', 1500, 3000)],
      );
    });

    test('refusals leave the library unchanged', () async {
      final a = await add('A');
      final b = await add('B');
      final copied = await repo.createBook(
        const NewBook(
          title: 'Copy',
          files: [NewBookFile(relativePath: 'c.mp3')],
        ),
      );
      final multi = await repo.createBook(
        NewBook(title: 'Multi', files: [linked('m1.mp3'), linked('m2.mp3')]),
      );
      final folder = await repo.createFolder(title: 'F');
      Future<BindRefusal?> why(List<String> ids) async =>
          (await binder.bind(ids)).refusal;
      expect(await why([a.id]), BindRefusal.tooFewBooks);
      expect(await why([a.id, a.id]), BindRefusal.tooFewBooks);
      expect(await why([a.id, 'nope']), BindRefusal.notFound);
      expect(await why([a.id, folder.id]), BindRefusal.notFound);
      expect(await why([a.id, multi.id]), BindRefusal.multiPart);
      expect(await why([a.id, copied.id]), BindRefusal.copiedPart);
      playing = {b.id};
      expect(await why([a.id, b.id]), BindRefusal.bookPlaying);
      playing = {};
      final missing = LibraryBinder(
        db,
        features: features,
        checkAvailability: (id) async => BookAvailability(
          bookId: id,
          fileCount: 1,
          missingFileIndexes: id == b.id ? [0] : [],
        ),
      );
      expect(
        (await missing.bind([a.id, b.id])).refusal,
        BindRefusal.fileMissing,
      );
      expect(await titles(), ['A', 'B', 'Copy', 'Multi', 'F']);
    });

    test('progress: furthest source wins, nothing lost', () async {
      final a = await add('A');
      final b = await add('B');
      final c = await add('C');
      await progress.markFinished(a.id);
      await progress.setPosition(b.id, 400);
      await progress.flush();
      final r = await binder.bind([a.id, b.id, c.id]);
      final p = (await progress.getProgress(r.book!.id))!;
      expect(p.positionMs, 1400);
      expect(p.finished, isFalse);
      expect(await progress.getProgress(a.id), isNull);
    });

    test('all finished sources make a finished book', () async {
      final a = await add('A');
      final b = await add('B');
      await progress.markFinished(a.id);
      await progress.markFinished(b.id);
      final r = await binder.bind([a.id, b.id]);
      final p = (await progress.getProgress(r.book!.id))!;
      expect(p.finished, isTrue);
      expect(p.positionMs, 2000);
    });

    test(
      'bookmarks follow with shifted positions and keep their ids',
      () async {
        final a = await add('A');
        final b = await add('B');
        final m = await bookmarks.insert(
          bookId: b.id,
          positionMs: 250,
          createdAt: DateTime.utc(2026),
          kind: BookmarkKind.manual,
          note: 'keep',
        );
        final r = await binder.bind([a.id, b.id]);
        final list = await bookmarks.list(r.book!.id);
        expect(list.single.id, m.id);
        expect(list.single.positionMs, 1250);
        expect(list.single.note, 'keep');
      },
    );
  });

  group('unbind', () {
    test('bind then unbind gives back equivalent books', () async {
      await add('X');
      final a = await add(
        'Part A',
        author: 'Ann',
        cover: 'Covers/a.jpg',
        chapters: const [NewBookChapter(title: 'a1', startMs: 0, endMs: 1000)],
      );
      final b = await add(
        'Part B',
        author: 'Bob',
        durationMs: 2000,
        chapters: const [NewBookChapter(title: 'b1', startMs: 0, endMs: 2000)],
      );
      await repo.updateBookDetails(b.id, author: const FieldChange('Bobby'));
      await progress.setPosition(b.id, 700);
      await progress.flush();
      final m = await bookmarks.insert(
        bookId: b.id,
        positionMs: 300,
        createdAt: DateTime.utc(2026),
        kind: BookmarkKind.manual,
      );
      final bound = (await binder.bind([a.id, b.id], title: 'Saga')).book!;
      expect(await titles(), ['X', 'Saga']);
      final y = await add('Y');
      final r = await binder.unbind(bound.id);
      expect(r.isDone, isTrue);
      expect(y.sortOrder, 2);
      expect(await titles(), ['X', 'Part A', 'Part B', 'Y']);
      expect([for (final bk in r.books) bk.id], [a.id, b.id]);
      expect(r.books[0].author, 'Ann');
      expect(r.books[0].coverPath, 'Covers/a.jpg');
      expect(r.books[1].author, 'Bobby');
      expect(r.books[0].addedAt, a.addedAt);
      expect(await repo.editedByUser(b.id), {MissingDetail.author});
      expect((await progress.getProgress(b.id))!.positionMs, 700);
      expect((await progress.getProgress(a.id))!.positionMs, 0);
      expect((await bookmarks.list(b.id)).single.id, m.id);
      expect((await bookmarks.list(b.id)).single.positionMs, 300);
      expect(await repo.getItem(bound.id), isNull);
      final db2 = (await repo.getBook(b.id))!;
      expect(db2.files.single.relativePath, 'Part B.mp3');
      expect(db2.chapters.single.title, 'b1');
      expect(db2.chapters.single.endMs, 2000);
      final rows = await db
          .customSelect("SELECT key FROM settings WHERE key LIKE '%bound%'")
          .get();
      expect(rows, isEmpty);
    });

    test('the details go to the bound book and come back', () async {
      final a = await add('A');
      final b = await add('B');
      final c = await add('C');
      await repo.updateBookDetails(b.id, isbn: const FieldChange(null));
      await repo.fillMissingDetails(
        b.id,
        author: 'Bob',
        details: const BookDetailValues(narrators: ['Ann']),
        source: const DetailSource.plugin('p'),
      );
      await repo.fillMissingDetails(
        c.id,
        details: const BookDetailValues(publisher: 'House'),
        source: const DetailSource.file(),
      );
      Future<Map<String, String>> of(String id) async =>
          describeMetadata(await repo.getMetadata(id));
      final before = [
        for (final x in [a, b, c]) await of(x.id),
      ];

      final bound = (await binder.bind([a.id, b.id, c.id])).book!;
      expect(await of(bound.id), {
        'author': 'Bob @ null',
        'narrators': '[Ann] @ plugin(p)',
        'isbn': 'cleared @ user',
      });

      expect((await binder.unbind(bound.id)).isDone, isTrue);
      expect([
        for (final x in [a, b, c]) await of(x.id),
      ], before);
    });

    test('played audio and the answer about it move both ways', () async {
      final a = await add('A', durationMs: 60000);
      final b = await add('B', durationMs: 90000);
      const played = [PlayedSpan(0, 20000), PlayedSpan(40000, 60000)];
      await progress.setPosition(a.id, 60000, played: played);
      await progress.setPosition(
        b.id,
        5000,
        played: const [PlayedSpan(2000, 30000)],
      );
      await progress.flush();
      await progress.answerHeardBefore(a.id, heard: false, upToMs: 40000);

      final one = (await binder.bind([a.id, b.id])).book!;
      expect(await progress.playedSpans(one.id), const [
        PlayedSpan(0, 20000),
        PlayedSpan(40000, 60000),
        PlayedSpan(62000, 90000),
      ]);
      // B was begun and not asked about.
      expect(await progress.heardBefore(one.id), isNull);

      await progress.setPosition(
        one.id,
        70000,
        played: const [PlayedSpan(55000, 70000)],
      );
      await progress.flush();
      expect((await binder.unbind(one.id)).isDone, isTrue);
      expect(await progress.playedSpans(a.id), played);
      expect(await progress.playedSpans(b.id), const [PlayedSpan(0, 30000)]);
      expect(await progress.heardBefore(a.id), isFalse);
      expect(await progress.heardBefore(b.id), isNull);

      await progress.answerHeardBefore(b.id, heard: true, upToMs: 5000);
      final again = (await binder.bind([a.id, b.id])).book!;
      expect(await progress.heardBefore(again.id), isFalse);
      await binder.unbind(again.id);
      expect(await progress.heardBefore(b.id), isFalse);
    });

    test('listening after binding is carried to the parts', () async {
      final a = await add('A');
      final b = await add('B', durationMs: 2000);
      final c = await add('C');
      final bound = (await binder.bind([a.id, b.id, c.id])).book!;
      await progress.setPosition(bound.id, 1500);
      await progress.flush();
      final r = await binder.unbind(bound.id);
      final [pa, pb, pc] = [
        for (final bk in r.books) await progress.getProgress(bk.id),
      ];
      expect(pa!.finished, isTrue);
      expect(pb!.positionMs, 500);
      expect(pb.finished, isFalse);
      expect(pc!.positionMs, 0);
    });

    test('a bookmark made on the bound book lands on its part', () async {
      final a = await add('A');
      final b = await add('B');
      final bound = (await binder.bind([a.id, b.id])).book!;
      await bookmarks.insert(
        bookId: bound.id,
        positionMs: 1100,
        createdAt: DateTime.utc(2026),
        kind: BookmarkKind.manual,
      );
      final r = await binder.unbind(bound.id);
      expect(await bookmarks.list(r.books[0].id), isEmpty);
      expect((await bookmarks.list(r.books[1].id)).single.positionMs, 100);
    });

    test('refusals: unknown, single-part, playing', () async {
      final a = await add('A');
      final b = await add('B');
      expect((await binder.unbind('nope')).refusal, UnbindRefusal.notFound);
      expect((await binder.unbind(a.id)).refusal, UnbindRefusal.notBound);
      final bound = (await binder.bind([a.id, b.id])).book!;
      playing = {bound.id};
      expect(
        (await binder.unbind(bound.id)).refusal,
        UnbindRefusal.bookPlaying,
      );
      expect(await titles(), ['A']);
    });

    test('a book without the memory splits by file name', () async {
      final bound = await repo.createBook(
        NewBook(
          title: 'Saga',
          author: 'Zed',
          files: [linked('one.mp3'), linked('two.m4b')],
        ),
      );
      final r = await binder.unbind(bound.id);
      expect([for (final bk in r.books) bk.title], ['one', 'two']);
      expect(r.books.every((bk) => bk.author == 'Zed'), isTrue);
    });

    test('deleting a bound book removes its memory', () async {
      final a = await add('A');
      final b = await add('B');
      final bound = (await binder.bind([a.id, b.id])).book!;
      await repo.delete(bound.id);
      final rows = await db
          .customSelect("SELECT key FROM settings WHERE key LIKE 'book.%'")
          .get();
      expect(rows, isEmpty);
    });
  });
}
