/// Steps for the schema migration scenarios (LIB-107): real database files
/// in a temp directory, migrated by [LibraryMigrationRunner].
library;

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
import 'package:test/test.dart';

import '../fixtures/db/v0_fixture.dart';
import '../library/migration_test_support.dart';
import 'registry.dart';

/// The temp directory and database file of one migration scenario.
final class _MigrationWorld {
  _MigrationWorld()
    : dir = Directory.systemTemp.createTempSync('golpo_bdd_migrate_');

  static _MigrationWorld of(ScenarioContext ctx) =>
      (ctx.state['migrationWorld'] ??= _MigrationWorld()) as _MigrationWorld;

  final Directory dir;
  String get path => '${dir.path}/$dbName';

  LibraryOpenOutcome? outcome;

  void dispose() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}

/// Registers the schema migration steps.
void registerLibraryMigrationSteps(StepRegistry registry) {
  registry.define(
    'a database at the previous schema version with books and positions',
    (ctx, args) {
      final w = _MigrationWorld.of(ctx);
      File(v0FixturePath).copySync(w.path);
      expect(userVersionOf(w.path), 0);
    },
  );

  registry.define('the new app version launches', (ctx, args) async {
    final w = _MigrationWorld.of(ctx);
    // The new version knows the step from the previous schema.
    w.outcome = await testRunner(
      migrations: LibraryMigrations(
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
      ),
    ).prepare(w.path);
  });

  registry.define(
    'the schema is migrated and all books and positions are intact',
    (ctx, args) async {
      final w = _MigrationWorld.of(ctx);
      try {
        expect(w.outcome, isA<LibraryOpened>());
        expect((w.outcome! as LibraryOpened).migrated, isTrue);
        final db = LibraryDatabase(NativeDatabase(File(w.path)));
        try {
          final repo = DriftLibraryRepository(db);
          expect((await repo.getBook(v0BookA))?.book.title, 'Pather Panchali');
          expect((await repo.getBook(v0BookB))?.book.title, 'Débuts');
          final positions = {
            for (final p in await db.select(db.progress).get())
              p.bookId: p.positionMs,
          };
          expect(positions, {v0BookA: 754321, v0BookB: 3600000});
          expect(await db.select(db.settings).get(), isEmpty);
        } finally {
          await db.close();
        }
      } finally {
        w.dispose();
      }
    },
  );

  registry.define('a migration is about to run', (ctx, args) async {
    final w = _MigrationWorld.of(ctx);
    await createV1(w.path);
    final original = hashOf(w.path);
    final backup = LibraryDbFiles.backup(w.path);
    // At every point of the run after the copy is made, the copy must be
    // there and identical to the original.
    final seen = <MigrationPoint, bool>{};
    w.outcome = await testRunner(
      migrations: testMigrations(),
      hook: (point) {
        final copy = File(backup);
        seen[point] = copy.existsSync() && hashOf(backup) == original;
      },
    ).prepare(w.path);
    ctx.state['copySeen'] = seen;
    ctx.state['original'] = original;
  });

  registry.define(
    'a copy of the database is kept until the migration succeeds',
    (ctx, args) {
      final w = _MigrationWorld.of(ctx);
      try {
        final seen = ctx.state['copySeen']! as Map<MigrationPoint, bool>;
        const duringMigration = [
          MigrationPoint.backupCommitted,
          MigrationPoint.markerWritten,
          MigrationPoint.versionStarted,
          MigrationPoint.versionApplied,
          MigrationPoint.versionCommitted,
          MigrationPoint.migrationVerified,
        ];
        for (final point in duringMigration) {
          expect(seen[point], isTrue, reason: point.name);
        }
        expect(w.outcome, isA<LibraryOpened>());
        expect(userVersionOf(w.path), 3);
        // Kept past success until the next successful start.
        expect(hashOf(LibraryDbFiles.backup(w.path)), ctx.state['original']);
      } finally {
        w.dispose();
      }
    },
  );
}
