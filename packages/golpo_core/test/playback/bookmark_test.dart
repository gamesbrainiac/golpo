@Tags(['bookmarks'])
library;

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../support/bookmark_test_world.dart';
import 'bookmark_store_contract.dart';

const _book = 'book';

Future<BookmarkStoreFixture> _fakeFixture() async {
  var store = FakeBookmarkStore(['a', 'b']);
  return BookmarkStoreFixture(
    store: store,
    bookId: 'a',
    otherBookId: 'b',
    removeBook: (id) async => store.removeBook(id),
    reopen: () async => store = store.reopened(),
    dispose: () async {},
  );
}

Future<BookmarkStoreFixture> _driftFixture() async {
  final w = BookmarkWorld.create();
  final a = await w.addBook('a');
  final b = await w.addBook('b');
  return BookmarkStoreFixture(
    store: w.store,
    bookId: a,
    otherBookId: b,
    removeBook: (id) async => w.deleter.delete(id),
    reopen: () async {
      await w.reopen();
      return w.store;
    },
    dispose: w.close,
  );
}

/// A service over either store, with its own clock and a way to delete the
/// book.
final class _ServiceFixture {
  _ServiceFixture(this.service, this.clock, this.bookId, this.dispose);

  final BookmarkService service;
  final FakeClock clock;
  final String bookId;
  final Future<void> Function() dispose;
}

Future<_ServiceFixture> _fakeService() async {
  final clock = FakeClock(DateTime.utc(2026, 12, 10, 8));
  return _ServiceFixture(
    BookmarkService(FakeBookmarkStore([_book]), clock: clock),
    clock,
    _book,
    () async {},
  );
}

Future<_ServiceFixture> _driftService() async {
  final w = BookmarkWorld.create();
  final id = await w.addBook('Dune');
  return _ServiceFixture(w.service, w.clock, id, w.close);
}

void _serviceTests(String name, Future<_ServiceFixture> Function() create) {
  group('BookmarkService on $name', () {
    late _ServiceFixture f;
    setUp(() async => f = await create());
    tearDown(() => f.dispose());

    Future<void> failsWith(Future<Object?> action, BookmarkFailure failure) =>
        expectLater(
          action,
          throwsA(
            isA<BookmarkException>().having(
              (e) => e.failure,
              'failure',
              failure,
            ),
          ),
        );

    test('adds without a note and stamps the clock time', () async {
      final added = await f.service.add(f.bookId, 3730000);
      expect(added.created, isTrue);
      expect(added.bookmark.positionMs, 3730000);
      expect(added.bookmark.note, isNull);
      expect(added.bookmark.kind, BookmarkKind.manual);
      expect(
        added.bookmark.createdAt.millisecondsSinceEpoch,
        f.clock.now().millisecondsSinceEpoch,
      );
    });

    test('adds with a trimmed note; a blank note is no note', () async {
      final a = await f.service.add(f.bookId, 1000, note: '  Great quote ');
      expect(a.bookmark.note, 'Great quote');
      final b = await f.service.add(f.bookId, 5000, note: '   ');
      expect(b.bookmark.note, isNull);
    });

    test('note length is bounded', () async {
      final ok = 'x' * BookmarkService.maxNoteLength;
      expect((await f.service.add(f.bookId, 1000, note: ok)).created, isTrue);
      await failsWith(
        f.service.add(f.bookId, 9000, note: '${ok}x'),
        BookmarkFailure.noteTooLong,
      );
      final b = (await f.service.add(f.bookId, 2000)).bookmark;
      await failsWith(
        f.service.setNote(b.id, '${ok}x'),
        BookmarkFailure.noteTooLong,
      );
      expect(await f.service.count(f.bookId), 2);
    });

    test('a negative position is rejected, one past the end is kept', () async {
      await failsWith(
        f.service.add(f.bookId, -1),
        BookmarkFailure.invalidPosition,
      );
      await failsWith(
        f.service.addAutomatic(f.bookId, -1000),
        BookmarkFailure.invalidPosition,
      );
      final far = await f.service.add(f.bookId, 99 * 3600 * 1000);
      expect(far.created, isTrue);
      expect(await f.service.count(f.bookId), 1);
    });

    test('an unknown book is rejected', () async {
      await failsWith(f.service.add('nope', 1000), BookmarkFailure.unknownBook);
    });

    group('duplicate guard', () {
      test('the same second returns the existing manual bookmark', () async {
        final first = await f.service.add(f.bookId, 3730000, note: 'a');
        for (final ms in [3730000, 3730001, 3730500, 3730999]) {
          final again = await f.service.add(f.bookId, ms, note: 'b');
          expect(again.created, isFalse, reason: '$ms');
          expect(again.bookmark, first.bookmark);
        }
        expect(await f.service.count(f.bookId), 1);
        expect((await f.service.get(first.bookmark.id))!.note, 'a');
      });

      test('the neighbouring seconds are not duplicates', () async {
        await f.service.add(f.bookId, 3730000);
        expect((await f.service.add(f.bookId, 3729999)).created, isTrue);
        expect((await f.service.add(f.bookId, 3731000)).created, isTrue);
        expect(await f.service.count(f.bookId), 3);
      });

      test('an automatic bookmark does not block a manual one', () async {
        await f.service.addAutomatic(f.bookId, 3730000);
        final manual = await f.service.add(f.bookId, 3730200);
        expect(manual.created, isTrue);
        expect(manual.bookmark.kind, BookmarkKind.manual);
        expect(await f.service.count(f.bookId), 2);
      });

      test('an automatic bookmark is skipped beside any bookmark', () async {
        final manual = await f.service.add(f.bookId, 1000);
        final auto = await f.service.addAutomatic(f.bookId, 1900);
        expect(auto.created, isFalse);
        expect(auto.bookmark, manual.bookmark);
        final first = await f.service.addAutomatic(f.bookId, 5000);
        final second = await f.service.addAutomatic(f.bookId, 5100);
        expect(second.created, isFalse);
        expect(second.bookmark, first.bookmark);
      });

      test('two adds at once make one bookmark', () async {
        final both = await Future.wait([
          f.service.add(f.bookId, 7000),
          f.service.add(f.bookId, 7400),
        ]);
        expect(both.where((a) => a.created), hasLength(1));
        expect(await f.service.count(f.bookId), 1);
      });

      test('a deleted position can be bookmarked again', () async {
        final a = await f.service.add(f.bookId, 7000);
        await f.service.delete(a.bookmark.id);
        expect((await f.service.add(f.bookId, 7000)).created, isTrue);
      });
    });

    test('lists by position', () async {
      await f.service.add(f.bookId, 9000);
      await f.service.addAutomatic(f.bookId, 1000);
      await f.service.add(f.bookId, 5000);
      expect(
        [for (final b in await f.service.list(f.bookId)) b.positionMs],
        [1000, 5000, 9000],
      );
    });

    group('notes', () {
      test('a note turns an automatic bookmark manual', () async {
        final auto = (await f.service.addAutomatic(f.bookId, 1000)).bookmark;
        final edited = await f.service.setNote(auto.id, 'Revisit');
        expect(edited.kind, BookmarkKind.manual);
        expect(edited.note, 'Revisit');
        expect(edited.createdAt, auto.createdAt);
        expect(await f.service.oldestAutomatic(f.bookId, limit: 20), isEmpty);
        expect(await f.service.count(f.bookId, kind: BookmarkKind.manual), 1);
      });

      test('a blank note leaves an automatic bookmark automatic', () async {
        final auto = (await f.service.addAutomatic(f.bookId, 1000)).bookmark;
        final same = await f.service.setNote(auto.id, '  ');
        expect(same.kind, BookmarkKind.automatic);
        expect(same.note, isNull);
      });

      test('clearing a note keeps a manual bookmark manual', () async {
        final m = (await f.service.add(f.bookId, 1000, note: 'x')).bookmark;
        final cleared = await f.service.setNote(m.id, null);
        expect(cleared.kind, BookmarkKind.manual);
        expect(cleared.note, isNull);
      });

      test('an unknown bookmark is not found', () async {
        await failsWith(f.service.setNote(42, 'x'), BookmarkFailure.notFound);
      });
    });

    test('delete returns the bookmark and restore puts it back', () async {
      final a = (await f.service.add(f.bookId, 1000, note: 'keep')).bookmark;
      f.clock.advance(const Duration(minutes: 5));
      final gone = await f.service.delete(a.id);
      expect(gone, a);
      expect(await f.service.get(a.id), isNull);
      expect(await f.service.delete(a.id), isNull);
      await f.service.restore(gone!);
      expect(await f.service.get(a.id), a);
    });

    test('oldestAutomatic serves the cap query', () async {
      for (var i = 0; i < 4; i++) {
        await f.service.addAutomatic(f.bookId, (i + 1) * 10000);
        f.clock.advance(const Duration(seconds: 1));
      }
      await f.service.add(f.bookId, 500);
      final oldest = await f.service.oldestAutomatic(f.bookId, limit: 2);
      expect([for (final b in oldest) b.positionMs], [10000, 20000]);
    });

    test('the watch stream follows add, edit and delete', () async {
      final seen = <List<Bookmark>>[];
      final sub = f.service.watch(f.bookId).listen(seen.add);
      addTearDown(sub.cancel);
      Future<void> until(int n) async {
        while (seen.length < n) {
          await Future<void>.delayed(Duration.zero);
        }
      }

      await until(1);
      final a = (await f.service.add(f.bookId, 1000)).bookmark;
      await until(2);
      await f.service.setNote(a.id, 'n');
      await until(3);
      await f.service.delete(a.id);
      await until(4);
      expect([for (final l in seen) l.length], [0, 1, 1, 0]);
      expect(seen[2].single.note, 'n');
    });
  });
}

void main() {
  bookmarkStoreContract('FakeBookmarkStore', _fakeFixture);
  bookmarkStoreContract('DriftBookmarkStore', _driftFixture);
  _serviceTests('FakeBookmarkStore', _fakeService);
  _serviceTests('DriftBookmarkStore', _driftService);

  group('the playback feature', () {
    test('declares the table with a cascade at version 2', () {
      final feature = playbackLibraryFeature();
      expect(feature.id, 'playback');
      expect(feature.tables, ['playback_settings', 'playback_bookmarks']);
      expect(feature.bookTables, {'playback_bookmarks': 'book_id'});
      expect(feature.latestVersion, 2);
    });

    test(
      'deleting a book through LibraryDeleter removes its bookmarks',
      () async {
        final w = BookmarkWorld.create();
        addTearDown(w.close);
        final dune = await w.addBook('Dune');
        final emma = await w.addBook('Emma');
        await w.service.add(dune, 1000, note: 'a');
        await w.service.addAutomatic(dune, 5000);
        await w.service.add(emma, 2000);
        expect(await w.rowCount(), 3);

        final result = await w.deleter.delete(dune);

        expect(result, isA<DeleteCompleted>());
        expect(await w.service.list(dune), isEmpty);
        expect(await w.rowCount(), 1);
        expect(await w.service.count(emma), 1);
      },
    );

    test('deleting a folder removes the bookmarks of its books', () async {
      final w = BookmarkWorld.create();
      addTearDown(w.close);
      final shelf = await w.repo.createFolder(title: 'Shelf');
      final inside = (await w.repo.createBook(
        NewBook(title: 'In', parentId: shelf.id),
      )).id;
      final outside = await w.addBook('Out');
      await w.service.add(inside, 1000);
      await w.service.add(outside, 1000);

      await w.deleter.delete(shelf.id);

      expect(await w.service.count(inside), 0);
      expect(await w.rowCount(), 1);
    });

    test('bookmarks survive reopening the database file', () async {
      final w = BookmarkWorld.create();
      addTearDown(w.close);
      final id = await w.addBook('Dune');
      final added = (await w.service.add(id, 1000, note: 'kept')).bookmark;
      await w.reopen();
      expect(await w.service.list(id), [added]);
    });
  });

  group('migration from playback version 1', () {
    late Directory dir;
    late String path;

    setUp(() {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      dir = Directory.systemTemp.createTempSync('golpo_bookmarks_mig_');
      path = '${dir.path}/library.sqlite';
    });
    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    /// The playback feature as the previous build registered it.
    LibraryFeatureRegistry versionOne() {
      final current = playbackLibraryFeature();
      return LibraryFeatureRegistry()..register(
        LibraryFeature(
          id: current.id,
          tables: const ['playback_settings'],
          steps: [
            for (final s in current.steps)
              if (s.toVersion == 1) s,
          ],
        ),
      );
    }

    LibraryDatabase open(LibraryFeatureRegistry features) =>
        openLibraryDatabase(
          path,
          features: features,
          executor: NativeDatabase.new,
        );

    List<Map<String, Object?>> rows(String sql) {
      final db = sqlite3.open(path, mode: OpenMode.readOnly);
      try {
        return [for (final r in db.select(sql)) Map.of(r)];
      } finally {
        db.close();
      }
    }

    test('adds the table and keeps books, settings and progress', () async {
      final old = versionOne();
      var db = open(old);
      final repo = DriftLibraryRepository(db, features: old);
      final book = await repo.createBook(
        const NewBook(
          title: 'Dune',
          files: [NewBookFile(relativePath: 'd.mp3', durationMs: 600000)],
        ),
      );
      await DriftPlaybackSettingsStore(db)
          .setSkipForward(const Duration(seconds: 45));
      final progress = DriftProgressStore(db);
      await progress.setPosition(book.id, 123000);
      await progress.flush();
      await db.close();
      expect(
        rows("SELECT 1 FROM sqlite_master WHERE name = 'playback_bookmarks'"),
        isEmpty,
      );
      expect(
        rows(
          "SELECT version FROM feature_schema WHERE feature_id = 'playback'",
        ),
        [
          {'version': 1},
        ],
      );

      final current = LibraryFeatureRegistry()
        ..register(playbackLibraryFeature());
      db = open(current);
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();
      expect(
        rows(
          "SELECT version FROM feature_schema WHERE feature_id = 'playback'",
        ),
        [
          {'version': 2},
        ],
      );
      expect(
        await DriftPlaybackSettingsStore(db).skipForward(),
        const Duration(seconds: 45),
      );
      expect(
        (await DriftProgressStore(db).getProgress(book.id))?.positionMs,
        123000,
      );
      expect(
        await DriftLibraryRepository(db, features: current).getBook(book.id),
        isNotNull,
      );

      final service = BookmarkService(
        DriftBookmarkStore(db),
        clock: FakeClock(),
      );
      await service.add(book.id, 1000);
      expect(await service.count(book.id), 1);
      await DriftLibraryRepository(db, features: current).delete(book.id);
      expect(await service.count(book.id), 0);
    });

    test('an upgraded database has the same table as a new one', () async {
      final old = versionOne();
      await open(old).close();
      final upgraded = open(
        LibraryFeatureRegistry()..register(playbackLibraryFeature()),
      );
      await upgraded.customSelect('SELECT 1').get();
      await upgraded.close();
      final upgradedSql = rows(
        "SELECT name, sql FROM sqlite_master WHERE name LIKE 'playback_bookmarks%' "
        'ORDER BY name',
      );

      final fresh = File('${dir.path}/fresh.sqlite');
      final freshDb = openLibraryDatabase(
        fresh.path,
        features: LibraryFeatureRegistry()..register(playbackLibraryFeature()),
        executor: NativeDatabase.new,
      );
      await freshDb.customSelect('SELECT 1').get();
      await freshDb.close();
      final raw = sqlite3.open(fresh.path, mode: OpenMode.readOnly);
      final freshSql = [
        for (final r in raw.select(
          "SELECT name, sql FROM sqlite_master WHERE name LIKE 'playback_bookmarks%' "
          'ORDER BY name',
        ))
          Map.of(r),
      ];
      raw.close();

      expect(upgradedSql, hasLength(2)); // table and index
      expect(upgradedSql, freshSql);
      expect(
        [for (final r in upgradedSql) r['name']],
        containsAll(['playback_bookmarks', 'playback_bookmarks_book_position']),
      );
    });
  });
}
