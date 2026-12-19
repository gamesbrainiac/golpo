/// Schema v4: the acquisition audit record (add-search-and-downloads design,
/// "Drift tables ... `acquisition_attempts`").
library;

import 'library_migration.dart';

/// Step 3 -> 4: creates `acquisition_attempts` and its two indexes. Nothing
/// existing is touched. The table has no foreign key, so the history
/// survives plugin removal and book deletion.
const LibraryMigrationStep m0004AcquisitionAttempts = LibraryMigrationStep(
  toVersion: 4,
  name: 'm0004_acquisition_attempts',
  apply: _apply,
);

Future<void> _apply(MigrationContext db) async {
  await db.execute(
    'CREATE TABLE "acquisition_attempts" ("id" TEXT NOT NULL, "plugin_id" '
    'TEXT NOT NULL, "plugin_name" TEXT NOT NULL, "source_id" TEXT NOT NULL, '
    '"title" TEXT NOT NULL, "method" TEXT NOT NULL, "credit_cost" INTEGER '
    'NOT NULL, "confirmation_kind" TEXT NOT NULL DEFAULT \'sheet\' '
    'CHECK("confirmation_kind" = \'sheet\'), "outcome" TEXT NOT NULL, '
    '"error_code" TEXT NULL, "error_message" TEXT NULL, "started_at" INTEGER '
    'NOT NULL, "finished_at" INTEGER NULL, "library_book_id" TEXT NULL, '
    'PRIMARY KEY ("id"))',
  );
  await db.execute(
    'CREATE INDEX acquisition_attempts_started ON acquisition_attempts '
    '(started_at)',
  );
  await db.execute(
    'CREATE INDEX acquisition_attempts_plugin_started ON '
    'acquisition_attempts (plugin_id, started_at)',
  );
}
