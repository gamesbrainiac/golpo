import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/db/migrations/m0002_linked_files.dart';
import 'package:golpo_core/library/db/migrations/m0003_author_search.dart';
import 'package:golpo_core/library/db/migrations/m0004_acquisition_attempts.dart';
import 'package:golpo_core/library/db/migrations/m0005_companion_texts.dart';
import 'package:golpo_core/library/db/migrations/m0006_recent_searches.dart';
import 'package:golpo_core/library/db/migrations/m0007_downloads.dart';
import 'package:golpo_core/library/db/migrations/m0008_play_queue.dart';
import 'package:golpo_core/library/db/migrations/m0009_heard_points.dart';
import 'package:golpo_core/library/db/migrations/m0010_book_details.dart';
import 'package:golpo_core/library/db/migrations/m0011_listening_history.dart';
import 'package:golpo_core/library/db/migrations/m0012_names.dart';
import 'package:golpo_core/library/db/migrations/m0013_audio_text_maps.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../fixtures/db/v0_fixture.dart';
import 'migration_test_support.dart';

/// The whole observable schema of [path]: `sqlite_master` plus every
/// table's columns, indexes and foreign keys.
List<Object?> schemaOf(String path) {
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    final master = db.select(
      'SELECT type, name, tbl_name, sql FROM sqlite_master WHERE name NOT '
      "LIKE 'sqlite_stat%' ORDER BY type, name",
    );
    final tables = [
      for (final r in master)
        if (r['type'] == 'table') r['name'] as String,
    ];
    List<Map<String, Object?>> rows(String sql) => [
      for (final r in db.select(sql)) Map.of(r),
    ];
    return [
      for (final r in master) Map.of(r),
      for (final t in tables) ...[
        rows('PRAGMA table_info("$t")'),
        rows('PRAGMA index_list("$t")')
          ..sort((a, b) => '${a['name']}'.compareTo('${b['name']}')),
        rows('PRAGMA foreign_key_list("$t")'),
      ],
    ];
  } finally {
    db.close();
  }
}

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('golpo_migrate_');
    path = '${dir.path}/$dbName';
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Matcher failedWith(
    LibraryMigrationFailure reason, {
    bool intact = true,
    String? step,
  }) => isA<LibraryMigrationFailed>()
      .having((o) => o.reason, 'reason', reason)
      .having((o) => o.databaseIntact, 'databaseIntact', intact)
      .having((o) => o.failedStep, 'failedStep', step);

  group('v0 fixture', () {
    test('migrates to v1 keeping data and matching the v1 schema', () async {
      File(v0FixturePath).copySync(path);
      final before = hashOf(path);
      final migrations = LibraryMigrations(
        targetVersion: 13,
        steps: [
          v0ToV1Step,
          m0002LinkedFiles,
          m0003AuthorSearch,
          m0004AcquisitionAttempts,
          m0005CompanionTexts,
          m0006RecentSearches,
          m0007Downloads,
          m0008PlayQueue,
          m0009HeardPoints,
          m0010BookDetails,
          m0011ListeningHistory,
          m0012Names,
          m0013AudioTextMaps,
        ],
      );

      final outcome = await testRunner(migrations: migrations).prepare(path);

      expect(outcome, isA<LibraryOpened>());
      final opened = outcome as LibraryOpened;
      expect(
        (opened.fromVersion, opened.toVersion, opened.migrated),
        (0, 13, true),
      );
      expect(userVersionOf(path), 13);
      // The pre-migration copy is the untouched fixture.
      expect(hashOf(LibraryDbFiles.backup(path)), before);
      expect(File(LibraryDbFiles.marker(path)).existsSync(), isFalse);

      final fresh = '${dir.path}/fresh.sqlite';
      final freshDb = LibraryDatabase(NativeDatabase(File(fresh)));
      await freshDb.customSelect('SELECT 1').get();
      await freshDb.close();
      expect(schemaOf(path), schemaOf(fresh));

      final db = LibraryDatabase(NativeDatabase(File(path)));
      try {
        final repo = DriftLibraryRepository(db);
        final a = await repo.getBook(v0BookA);
        final b = await repo.getBook(v0BookB);
        expect(a?.book.title, 'Pather Panchali');
        expect(a?.book.parentId, v0FolderId);
        expect(a?.files.map((f) => f.relativePath), ['01.mp3', '02.mp3']);
        expect(a?.chapters, hasLength(2));
        expect(b?.book.title, 'Débuts');
        final progress = await db.select(db.progress).get();
        final byBook = {for (final p in progress) p.bookId: p};
        expect(byBook[v0BookA]?.positionMs, 754321);
        expect(byBook[v0BookA]?.speed, isNull);
        expect(
          byBook[v0BookA]?.lastPlayedAt?.toUtc(),
          DateTime.fromMillisecondsSinceEpoch(v0PlayedAt * 1000, isUtc: true),
        );
        expect(byBook[v0BookB]?.finished, isTrue);
        expect(byBook[v0BookB]?.positionBeforeFinishMs, 1234567);
        expect(await db.select(db.chapters).get(), hasLength(2));
        expect(await db.select(db.settings).get(), isEmpty);
      } finally {
        await db.close();
      }
    });

    test('without a step from v0 nothing is touched', () async {
      File(v0FixturePath).copySync(path);
      final before = hashOf(path);

      final outcome = await testRunner().prepare(path);

      expect(outcome, failedWith(LibraryMigrationFailure.noMigrationPath));
      expect(hashOf(path), before);
      expect(filesIn(dir), [dbName]);
    });
  });

  group('opening', () {
    test('creates a new database when there is none', () async {
      final outcome = await testRunner().prepare(path);

      expect(outcome, isA<LibraryOpened>());
      expect((outcome as LibraryOpened).created, isTrue);
      expect(outcome.migrated, isFalse);
      expect(userVersionOf(path), LibraryDatabase.currentSchemaVersion);
      expect(filesIn(dir), [dbName]);
    });

    test('replaces an empty file and creates missing directories', () async {
      File(path).createSync();
      expect(await testRunner().prepare(path), isA<LibraryOpened>());
      expect(userVersionOf(path), LibraryDatabase.currentSchemaVersion);

      final nested = '${dir.path}/a/b/$dbName';
      expect(await testRunner().prepare(nested), isA<LibraryOpened>());
      expect(userVersionOf(nested), LibraryDatabase.currentSchemaVersion);
    });

    test('opens a current database without changing it', () async {
      await testRunner().prepare(path); // creates a current database
      final before = hashOf(path);

      final outcome = await testRunner().prepare(path);

      expect(outcome, isA<LibraryOpened>());
      final opened = outcome as LibraryOpened;
      const current = LibraryDatabase.currentSchemaVersion;
      expect((opened.fromVersion, opened.toVersion), (current, current));
      expect((opened.migrated, opened.created), (false, false));
      expect(hashOf(path), before);
      expect(filesIn(dir), [dbName]);
    });

    test('refuses a newer database without touching it', () async {
      await createV1(path);
      final raw = sqlite3.open(path);
      raw.execute('PRAGMA user_version = 7');
      raw.close();
      final before = hashOf(path);

      final outcome = await testRunner(migrations: testMigrations())
          .prepare(path);

      expect(outcome, isA<LibraryNewerSchema>());
      final newer = outcome as LibraryNewerSchema;
      expect((newer.foundVersion, newer.supportedVersion), (7, 3));
      expect(hashOf(path), before);
      expect(filesIn(dir), [dbName]);
    });

    test('sees a newer version that is only in the WAL', () async {
      await createV1(path, wal: true);
      final writer = sqlite3.open(path);
      writer.execute('PRAGMA wal_autocheckpoint = 0');
      writer.execute('PRAGMA user_version = 14');
      final crashed = snapshot(dir);
      writer.close();
      addTearDown(() => crashed.deleteSync(recursive: true));
      final crashedPath = '${crashed.path}/$dbName';
      final before = hashOf(crashedPath);

      final outcome = await testRunner().prepare(crashedPath);

      expect(outcome, isA<LibraryNewerSchema>());
      expect((outcome as LibraryNewerSchema).foundVersion, 14);
      expect(hashOf(crashedPath), before);
    });

    test('reports a file that is not a database as corrupt', () async {
      File(path).writeAsStringSync('not a database at all ' * 20);
      final before = hashOf(path);

      expect(await testRunner().prepare(path), isA<LibraryCorrupt>());
      expect(hashOf(path), before);
    });

    test('reports a damaged database as corrupt and keeps it', () async {
      await createV1(path);
      final bytes = File(path).readAsBytesSync();
      // Wreck every page after the first (the schema stays readable).
      for (var i = 4096; i < bytes.length; i++) {
        bytes[i] = 0x5a;
      }
      File(path).writeAsBytesSync(bytes);
      final before = hashOf(path);

      for (final target in [1, 3]) {
        final outcome = await testRunner(
          migrations: testMigrations(target: target),
        ).prepare(path);
        expect(outcome, isA<LibraryCorrupt>(), reason: 'target $target');
        expect(hashOf(path), before);
        expect(filesIn(dir), [dbName]);
      }
    });
  });

  group('migrating', () {
    test('runs every step in order and keeps the copy', () async {
      await createV1(path);
      final before = hashOf(path);

      final outcome = await testRunner(migrations: testMigrations())
          .prepare(path);

      expect(outcome, isA<LibraryOpened>());
      final opened = outcome as LibraryOpened;
      expect((opened.fromVersion, opened.toVersion), (1, 3));
      expect(opened.migrated, isTrue);
      expect(userVersionOf(path), 3);
      expect(hashOf(LibraryDbFiles.backup(path)), before);
      expect(filesIn(dir), [dbName, '$dbName.pre-migration']);
      final db = sqlite3.open(path);
      try {
        expect(db.select('SELECT position_ms FROM progress ORDER BY book_id'), [
          {'position_ms': 5001},
          {'position_ms': 4001},
        ]);
        expect(db.select('SELECT body FROM notes').single['body'], 'hi');
      } finally {
        db.close();
      }
    });

    test('keeps the copy until the next successful start', () async {
      await createV1(path);
      final runner = testRunner(migrations: testMigrations());
      await runner.prepare(path);
      expect(File(LibraryDbFiles.backup(path)).existsSync(), isTrue);

      final again = await runner.prepare(path);

      expect(again, isA<LibraryOpened>());
      expect((again as LibraryOpened).migrated, isFalse);
      expect(filesIn(dir), [dbName]);
    });

    test('a newer copy replaces an older one', () async {
      await createV1(path);
      await testRunner(migrations: testMigrations(target: 2)).prepare(path);
      final atV2 = hashOf(path);

      await testRunner(migrations: testMigrations()).prepare(path);

      expect(hashOf(LibraryDbFiles.backup(path)), atV2);
    });

    test('several steps for one version run in one transaction', () async {
      await createV1(path);
      final before = hashOf(path);
      final order = <String>[];
      final migrations = LibraryMigrations(targetVersion: 2)
        ..add(
          LibraryMigrationStep(
            toVersion: 2,
            name: 'core',
            apply: (db) async {
              order.add('core');
              await db.execute('CREATE TABLE core_t (x)');
            },
          ),
        )
        ..add(
          LibraryMigrationStep(
            toVersion: 2,
            name: 'feature',
            apply: (db) async {
              order.add('feature');
              throw StateError('feature step failed');
            },
          ),
        );

      final outcome = await testRunner(migrations: migrations).prepare(path);

      expect(order, ['core', 'feature']);
      expect(
        outcome,
        failedWith(LibraryMigrationFailure.stepFailed, step: 'feature'),
      );
      expect(hashOf(path), before);
    });

    test('a throwing step restores the original', () async {
      await createV1(path);
      final before = hashOf(path);

      final outcome = await testRunner(
        migrations: testMigrations(failLast: true),
      ).prepare(path);

      expect(
        outcome,
        failedWith(LibraryMigrationFailure.stepFailed, step: 'test_failing_v3'),
      );
      final failed = outcome as LibraryMigrationFailed;
      expect((failed.fromVersion, failed.toVersion), (1, 3));
      expect(hashOf(path), before);
      expect(filesIn(dir), [dbName]);
    });

    test('a foreign key violation fails verification and restores', () async {
      await createV1(path);
      final before = hashOf(path);
      final migrations = LibraryMigrations(
        targetVersion: 2,
        steps: [
          LibraryMigrationStep(
            toVersion: 2,
            name: 'orphan',
            apply: (db) => db.execute(
              "INSERT INTO progress (book_id) VALUES ('no-such-book')",
            ),
          ),
        ],
      );

      final outcome = await testRunner(migrations: migrations).prepare(path);

      expect(outcome, failedWith(LibraryMigrationFailure.verificationFailed));
      expect(hashOf(path), before);
    });

    test('a full disk during the copy changes nothing', () async {
      await createV1(path);
      final before = hashOf(path);

      final outcome = await testRunner(
        migrations: testMigrations(),
        fileSystem: FaultyFileSystem(failWritesAfterBytes: 20000),
        chunkSize: 4096,
      ).prepare(path);

      expect(outcome, failedWith(LibraryMigrationFailure.insufficientStorage));
      expect(hashOf(path), before);
      expect(userVersionOf(path), 1);
      expect(filesIn(dir), [dbName]);
    });

    test('copies a WAL database with uncheckpointed writes', () async {
      await createV1(path, wal: true);
      final writer = sqlite3.open(path);
      writer.execute('PRAGMA wal_autocheckpoint = 0');
      writer.execute(
        'INSERT INTO items (id, kind, title, added_at) '
        "VALUES ('book-wal', 'book', 'Only in WAL', 0)",
      );
      final crashed = snapshot(dir);
      writer.close();
      addTearDown(() => crashed.deleteSync(recursive: true));
      final crashedPath = '${crashed.path}/$dbName';
      expect(File('$crashedPath-wal').lengthSync(), greaterThan(0));

      final outcome = await testRunner(migrations: testMigrations())
          .prepare(crashedPath);

      expect(outcome, isA<LibraryOpened>());
      final copy = sqlite3.open(
        LibraryDbFiles.backup(crashedPath),
        mode: OpenMode.readOnly,
      );
      try {
        expect(copy.select('PRAGMA user_version').single.values.single, 1);
        expect(
          copy.select("SELECT title FROM items WHERE id = 'book-wal'"),
          hasLength(1),
        );
      } finally {
        copy.close();
      }
    });

    test('a second prepare waits for a running migration', () async {
      await createV1(path);
      final release = Completer<void>();
      final started = Completer<void>();
      final events = <String>[];
      final migrations = LibraryMigrations(
        targetVersion: 2,
        steps: [
          LibraryMigrationStep(
            toVersion: 2,
            name: 'slow',
            apply: (db) async {
              events.add('step started');
              started.complete();
              await release.future;
              await db.execute('CREATE TABLE slow (x)');
              events.add('step done');
            },
          ),
        ],
      );
      final runner = testRunner(migrations: migrations);

      final first = runner.prepare(path);
      final second = testRunner(migrations: migrations).prepare(path).then((o) {
        events.add('second done');
        return o;
      });
      // Wait for the step itself, not for a fixed time: under load the backup
      // before the step can take longer than any short delay. The extra pause
      // then gives the second prepare time to finish if it wrongly did not wait.
      await started.future.timeout(const Duration(seconds: 30));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(events, ['step started']);
      release.complete();

      final results = await Future.wait([first, second]);
      expect(events, ['step started', 'step done', 'second done']);
      expect((results[0] as LibraryOpened).migrated, isTrue);
      expect((results[1] as LibraryOpened).migrated, isFalse);
    });
  });

  group('failure points', () {
    /// The hook calls of a run, in order.
    Future<List<MigrationPoint>> pointsOf(
      LibraryMigrations migrations, {
      bool wal = false,
    }) async {
      final scratch = Directory.systemTemp.createTempSync('golpo_points_');
      try {
        final p = '${scratch.path}/$dbName';
        await createV1(p, wal: wal);
        final points = <MigrationPoint>[];
        await testRunner(
          migrations: migrations,
          hook: points.add,
          chunkSize: 8192,
        ).prepare(p);
        return points;
      } finally {
        scratch.deleteSync(recursive: true);
      }
    }

    /// The pre-migration bytes of a fresh v1 database: checkpointed, as the
    /// runner copies it.
    Future<String> settledHash(String p) async {
      // The v1 database is already at version 1: checks, changes nothing.
      final runner = testRunner(
        migrations: LibraryMigrations(targetVersion: 1),
      );
      expect(await runner.prepare(p), isA<LibraryOpened>());
      return hashOf(p);
    }

    for (final wal in [false, true]) {
      final mode = wal ? 'WAL' : 'rollback journal';

      test('an injected failure at every point restores ($mode)', () async {
        final points = await pointsOf(testMigrations(), wal: wal);
        expect(points, contains(MigrationPoint.migrationVerified));
        for (var i = 0; i < points.length; i++) {
          final point = points[i];
          final caseDir = Directory.systemTemp.createTempSync('golpo_fail_');
          try {
            final p = '${caseDir.path}/$dbName';
            await createV1(p, wal: wal);
            final before = await settledHash(p);
            var calls = 0;

            final outcome = await testRunner(
              migrations: testMigrations(),
              chunkSize: 8192,
              hook: (_) {
                if (calls++ == i) throw StateError('injected at $point');
              },
            ).prepare(p);

            final expected = switch (point) {
              MigrationPoint.backupChunkCopied ||
              MigrationPoint.backupCopied ||
              MigrationPoint.backupCommitted =>
                LibraryMigrationFailure.backupFailed,
              MigrationPoint.migrationVerified =>
                LibraryMigrationFailure.verificationFailed,
              _ => LibraryMigrationFailure.stepFailed,
            };
            expect(outcome, failedWith(expected), reason: '#$i $point');
            expect(hashOf(p), before, reason: '#$i $point');
            expect(filesIn(caseDir), [dbName], reason: '#$i $point');
            expect(userVersionOf(p), 1, reason: '#$i $point');
          } finally {
            caseDir.deleteSync(recursive: true);
          }
        }
      });

      test('a kill at every point is repaired on restart ($mode)', () async {
        final points = await pointsOf(testMigrations(), wal: wal);
        for (var i = 0; i < points.length; i++) {
          final point = points[i];
          final caseDir = Directory.systemTemp.createTempSync('golpo_kill_');
          Directory? killed;
          try {
            final p = '${caseDir.path}/$dbName';
            await createV1(p, wal: wal);
            final before = await settledHash(p);
            var calls = 0;
            await testRunner(
              migrations: testMigrations(),
              chunkSize: 8192,
              hook: (_) {
                if (calls++ == i) killed = snapshot(caseDir);
              },
            ).prepare(p);

            final k = '${killed!.path}/$dbName';
            final restart = testRunner(migrations: testMigrations());
            final outcome = await restart.prepare(k);
            final markerWritten = points
                .sublist(0, i + 1)
                .contains(MigrationPoint.markerWritten);
            if (markerWritten) {
              // The marker reveals the interrupted migration: restored.
              expect(
                outcome,
                failedWith(LibraryMigrationFailure.interrupted),
                reason: '#$i $point',
              );
              expect(hashOf(k), before, reason: '#$i $point');
              expect(filesIn(killed!), [dbName], reason: '#$i $point');
              expect(userVersionOf(k), 1, reason: '#$i $point');
              // The start after that migrates again.
              expect(await restart.prepare(k), isA<LibraryOpened>());
              expect(userVersionOf(k), 3);
            } else {
              // Killed before the marker: the database was never touched.
              expect(outcome, isA<LibraryOpened>(), reason: '#$i $point');
              expect(
                hashOf(LibraryDbFiles.backup(k)),
                before,
                reason: '#$i $point',
              );
            }
          } finally {
            caseDir.deleteSync(recursive: true);
            killed?.deleteSync(recursive: true);
          }
        }
      });

      test('a kill while restoring is repaired on restart ($mode)', () async {
        final failing = testMigrations(failLast: true);
        final points = await pointsOf(failing, wal: wal);
        final restorePoints = [
          for (var i = 0; i < points.length; i++)
            if (points[i].name.startsWith('restore')) i,
        ];
        expect(restorePoints, hasLength(3));
        for (final i in restorePoints) {
          final caseDir = Directory.systemTemp.createTempSync('golpo_kill_');
          Directory? killed;
          try {
            final p = '${caseDir.path}/$dbName';
            await createV1(p, wal: wal);
            final before = await settledHash(p);
            var calls = 0;
            await testRunner(
              migrations: failing,
              chunkSize: 8192,
              hook: (_) {
                if (calls++ == i) killed = snapshot(caseDir);
              },
            ).prepare(p);

            final k = '${killed!.path}/$dbName';
            final outcome = await testRunner(migrations: failing).prepare(k);

            expect(
              outcome,
              failedWith(LibraryMigrationFailure.interrupted),
              reason: points[i].name,
            );
            expect(hashOf(k), before, reason: points[i].name);
            expect(filesIn(killed!), [dbName], reason: points[i].name);
          } finally {
            caseDir.deleteSync(recursive: true);
            killed?.deleteSync(recursive: true);
          }
        }
      });
    }
  });

  group('restore problems', () {
    /// A directory killed after the first version committed: the live file
    /// is half migrated and the marker and copy are in place.
    Future<(Directory, String)> killedMidway() async {
      await createV1(path);
      Directory? killed;
      await testRunner(
        migrations: testMigrations(),
        hook: (point) {
          if (point == MigrationPoint.versionCommitted && killed == null) {
            killed = snapshot(dir);
          }
        },
      ).prepare(path);
      addTearDown(() => killed!.deleteSync(recursive: true));
      final k = '${killed!.path}/$dbName';
      expect(userVersionOf(k), 2);
      return (killed!, k);
    }

    test('a missing copy leaves everything as found', () async {
      final (killed, k) = await killedMidway();
      File(LibraryDbFiles.backup(k)).deleteSync();
      final files = filesIn(killed);
      final live = hashOf(k);

      final outcome = await testRunner(migrations: testMigrations()).prepare(k);

      expect(
        outcome,
        failedWith(LibraryMigrationFailure.backupMissing, intact: false),
      );
      expect(hashOf(k), live);
      expect(filesIn(killed), files);
    });

    test('a damaged copy leaves everything as found', () async {
      final (killed, k) = await killedMidway();
      final copy = File(LibraryDbFiles.backup(k));
      final bytes = copy.readAsBytesSync();
      bytes[bytes.length - 1] ^= 0xff;
      copy.writeAsBytesSync(bytes);
      final files = filesIn(killed);
      final live = hashOf(k);

      final outcome = await testRunner(migrations: testMigrations()).prepare(k);

      expect(
        outcome,
        failedWith(LibraryMigrationFailure.backupDamaged, intact: false),
      );
      expect(hashOf(k), live);
      expect(hashOf(copy.path), isNot(live));
      expect(filesIn(killed), files);
    });

    test('an unreadable marker still restores a valid copy', () async {
      final (killed, k) = await killedMidway();
      File(LibraryDbFiles.marker(k)).writeAsStringSync('{garbage');

      final outcome = await testRunner(migrations: testMigrations()).prepare(k);

      expect(outcome, failedWith(LibraryMigrationFailure.interrupted));
      expect(userVersionOf(k), 1);
      expect(filesIn(killed), [dbName]);
    });

    test('a failed restore is retried on the next start', () async {
      await createV1(path);
      final before = hashOf(path);

      final outcome = await testRunner(
        migrations: testMigrations(failLast: true),
        fileSystem: FaultyFileSystem(failRenameTo: dbName),
      ).prepare(path);

      expect(
        outcome,
        failedWith(
          LibraryMigrationFailure.restoreFailed,
          intact: false,
          step: 'test_failing_v3',
        ),
      );
      expect(File(LibraryDbFiles.marker(path)).existsSync(), isTrue);

      final next = await testRunner(migrations: testMigrations(failLast: true))
          .prepare(path);

      expect(next, failedWith(LibraryMigrationFailure.interrupted));
      expect(hashOf(path), before);
      expect(filesIn(dir), [dbName]);
    });
  });

  group('openLibraryDatabase', () {
    test('prepares on first use and opens the database', () async {
      final db = openLibraryDatabase(path, executor: NativeDatabase.new);
      try {
        expect(await db.select(db.items).get(), isEmpty);
      } finally {
        await db.close();
      }
      expect(userVersionOf(path), LibraryDatabase.currentSchemaVersion);
    });

    test('queries fail with the outcome when it cannot open', () async {
      await createV1(path);
      final raw = sqlite3.open(path);
      raw.execute('PRAGMA user_version = 14');
      raw.close();
      final db = openLibraryDatabase(path, executor: NativeDatabase.new);
      try {
        await expectLater(
          db.select(db.items).get(),
          throwsA(
            isA<LibraryOpenException>().having(
              (e) => e.outcome,
              'outcome',
              isA<LibraryNewerSchema>(),
            ),
          ),
        );
      } finally {
        await db.close();
      }
      expect(userVersionOf(path), 14);
    });
  });

  group('LibraryMigrations', () {
    test('rejects steps beyond the target and duplicate names', () {
      final m = LibraryMigrations(targetVersion: 2, steps: [v1ToV2Step]);
      expect(() => m.add(v2ToV3Step), throwsArgumentError);
      expect(() => m.add(v1ToV2Step), throwsArgumentError);
    });

    test('has no plan across a version without steps', () {
      final m = LibraryMigrations(targetVersion: 3, steps: [v2ToV3Step]);
      expect(m.plan(1), isNull);
      expect(m.plan(2), [
        [v2ToV3Step],
      ]);
      expect(m.plan(3), isEmpty);
    });

    test('the core registry targets the current schema', () {
      expect(
        coreLibraryMigrations().targetVersion,
        LibraryDatabase.currentSchemaVersion,
      );
    });
  });
}
