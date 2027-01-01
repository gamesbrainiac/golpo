import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../fixtures/db/v1_fixture.dart';
import 'migration_runner_test.dart' show schemaOf;
import 'migration_test_support.dart';

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('golpo_m0002_');
    path = '${dir.path}/$dbName';
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test(
    'v1 fixture migrates to v5 keeping data and matching a new v5',
    () async {
      File(v1FixturePath).copySync(path);
      expect(userVersionOf(path), 1);
      final before = hashOf(path);

      final outcome = await testRunner(migrations: coreLibraryMigrations())
          .prepare(path);

      final opened = outcome as LibraryOpened;
      expect(
        (opened.fromVersion, opened.toVersion, opened.migrated),
        (1, 12, true),
      );
      expect(userVersionOf(path), 12);
      expect(hashOf(LibraryDbFiles.backup(path)), before);

      final fresh = '${dir.path}/fresh.sqlite';
      final freshDb = LibraryDatabase(NativeDatabase(File(fresh)));
      await freshDb.customSelect('SELECT 1').get();
      await freshDb.close();
      expect(schemaOf(path), schemaOf(fresh));

      final db = LibraryDatabase(NativeDatabase(File(path)));
      try {
        final repo = DriftLibraryRepository(db);
        final a = await repo.getBook(v1BookA);
        final b = await repo.getBook(v1BookB);
        expect(a?.book.title, 'Pather Panchali');
        expect(a?.book.isLinked, isFalse);
        expect(b?.book.isLinked, isFalse);
        expect(a?.files.map((f) => f.relativePath), ['01.mp3', '02.mp3']);
        expect(a?.files.map((f) => f.sizeBytes), [1000, 800]);
        expect(a?.files.map((f) => f.link), [null, null]);
        expect(b?.files.single.durationMs, 3600000);
        expect(a?.chapters, hasLength(2));
        final byBook = {
          for (final p in await db.select(db.progress).get()) p.bookId: p,
        };
        expect(byBook[v1BookA]?.positionMs, 754321);
        expect(byBook[v1BookA]?.speed, 1.25);
        expect(byBook[v1BookB]?.finished, isTrue);
        for (final part in await db.select(db.bookParts).get()) {
          expect(part.documentUri, isNull);
          expect(part.grantUri, isNull);
          expect(part.displayName, isNull);
          expect(part.modifiedAtMs, isNull);
        }
        expect(await db.select(db.linkedGrants).get(), isEmpty);
        // v3: every stored author was normalised for search.
        for (final item in await db.select(db.items).get()) {
          expect(
            item.authorNormalized,
            item.kind == ItemKind.book ? normalizeTitle(item.author ?? '') : '',
          );
        }
      } finally {
        await db.close();
      }
    },
  );

  test('a linked part is stored by reference and read back', () async {
    final db = LibraryDatabase(NativeDatabase.memory());
    try {
      final repo = DriftLibraryRepository(db);
      final modified = DateTime.fromMillisecondsSinceEpoch(1767225600000);
      final link = LinkedLocation(
        documentUri: 'content://docs/document/story',
        grantUri: 'content://docs/document/story',
        displayName: 'story.m4b',
        modifiedAt: modified,
      );
      final saved = await repo.createBook(
        NewBook(
          title: 'story',
          files: [
            NewBookFile(relativePath: 'story.m4b', sizeBytes: 42, link: link),
          ],
        ),
      );
      expect(saved.isLinked, isTrue);
      final read = await repo.getBook(saved.id);
      expect(read?.book.isLinked, isTrue);
      expect(read?.files.single.link, link);
      expect(read?.files.single.relativePath, 'story.m4b');
      expect(
        (await repo.listChildren(null))
            .whereType<LibraryBook>()
            .single
            .isLinked,
        isTrue,
      );
    } finally {
      await db.close();
    }
  });
}
