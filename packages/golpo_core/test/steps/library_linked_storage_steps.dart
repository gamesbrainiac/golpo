/// Steps for how linked files are stored and migrated (LIB-120, add-library
/// design L4): the part columns for a linked document and the v1 -> v2
/// migration that leaves every earlier part copied.
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../fixtures/db/v1_fixture.dart';
import '../library/migration_test_support.dart';
import 'library_repository_world.dart';
import 'registry.dart';

const _savedKey = 'linkedStorage.saved';
const _linkSize = 1234567;
final _linkModified = DateTime.fromMillisecondsSinceEpoch(1767225600000);

/// Registers the linked-file storage and migration steps.
void registerLibraryLinkedStorageSteps(StepRegistry registry) {
  registry.define('a book linked to the document {string} is saved', (
    ctx,
    args,
  ) async {
    final name = args[0]! as String;
    final w = LibraryWorld.of(ctx);
    final uri = 'content://com.android.providers/document/$name';
    final book = await w.repo.createBook(
      NewBook(
        title: name.split('.').first,
        files: [
          NewBookFile(
            relativePath: name,
            sizeBytes: _linkSize,
            link: LinkedLocation(
              documentUri: uri,
              grantUri: uri,
              displayName: name,
              modifiedAt: _linkModified,
            ),
          ),
        ],
      ),
    );
    ctx.state[_savedKey] = (book.id, uri, name);
  });

  registry.define(
    'its part stores the document reference, the covering grant, the display name, the size and the modified time',
    (ctx, args) async {
      final w = LibraryWorld.of(ctx);
      final (id, uri, name) = ctx.state[_savedKey]! as (String, String, String);
      final part = await (w.db.select(
        w.db.bookParts,
      )..where((t) => t.bookId.equals(id))).getSingle();
      expect(part.documentUri, uri);
      expect(part.grantUri, uri);
      expect(part.displayName, name);
      expect(part.sizeBytes, _linkSize);
      expect(part.modifiedAtMs, _linkModified.millisecondsSinceEpoch);
      final read = (await w.repo.getBook(id))!;
      expect(read.book.isLinked, isTrue);
      expect(read.files.single.link?.documentUri, uri);
    },
  );

  registry.define('its part stores no absolute path', (ctx, args) async {
    final w = LibraryWorld.of(ctx);
    try {
      final (id, uri, name) = ctx.state[_savedKey]! as (String, String, String);
      final part = await (w.db.select(
        w.db.bookParts,
      )..where((t) => t.bookId.equals(id))).getSingle();
      expect(part.relativePath, name);
      expect(part.relativePath, isNot(startsWith('/')));
      expect(part.relativePath, isNot(contains('://')));
      expect(part.relativePath, isNot(uri));
    } finally {
      await w.dispose();
    }
  });

  registry.define(
    'a library database from the schema version before linked files with books, parts, chapters and positions',
    (ctx, args) {
      final dir = Directory.systemTemp.createTempSync('golpo_bdd_m0002_');
      ctx.state['m0002.dir'] = dir;
      File(v1FixturePath).copySync('${dir.path}/$dbName');
      expect(userVersionOf('${dir.path}/$dbName'), 1);
    },
  );

  registry.define('the library is opened with linked files', (ctx, args) async {
    final dir = ctx.state['m0002.dir']! as Directory;
    ctx.state['m0002.outcome'] = await testRunner(
      migrations: coreLibraryMigrations(),
    ).prepare('${dir.path}/$dbName');
  });

  registry.define(
    'the schema is migrated and every book, part, chapter and position is intact',
    (ctx, args) async {
      final dir = ctx.state['m0002.dir']! as Directory;
      final path = '${dir.path}/$dbName';
      final outcome = ctx.state['m0002.outcome'];
      expect(outcome, isA<LibraryOpened>());
      expect((outcome! as LibraryOpened).migrated, isTrue);
      expect(userVersionOf(path), LibraryDatabase.currentSchemaVersion);
      final db = LibraryDatabase(NativeDatabase(File(path)));
      try {
        final repo = DriftLibraryRepository(db);
        final a = (await repo.getBook(v1BookA))!;
        final b = (await repo.getBook(v1BookB))!;
        expect(a.book.title, 'Pather Panchali');
        expect(b.book.title, 'Débuts');
        expect(
          a.files.map((f) => (f.relativePath, f.durationMs, f.sizeBytes)),
          [('01.mp3', 600000, 1000), ('02.mp3', 400000, 800)],
        );
        expect(b.files.map((f) => f.relativePath), ['book.m4b']);
        expect(a.chapters.map((c) => c.title), ['One', 'Two']);
        final positions = {
          for (final p in await db.select(db.progress).get())
            p.bookId: p.positionMs,
        };
        expect(positions, {v1BookA: 754321, v1BookB: 3600000});
      } finally {
        await db.close();
      }
    },
  );

  registry.define('every part is recorded as copied', (ctx, args) async {
    final dir = ctx.state['m0002.dir']! as Directory;
    final db = LibraryDatabase(NativeDatabase(File('${dir.path}/$dbName')));
    try {
      final parts = await db.select(db.bookParts).get();
      expect(parts, hasLength(3));
      for (final p in parts) {
        expect(p.documentUri, isNull);
        expect(p.grantUri, isNull);
      }
      final repo = DriftLibraryRepository(db);
      for (final id in [v1BookA, v1BookB]) {
        final book = (await repo.getBook(id))!;
        expect(book.book.isLinked, isFalse);
        expect(book.files.every((f) => f.link == null), isTrue);
      }
    } finally {
      await db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
  });
}
