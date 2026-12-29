# Library database

Drift schema v10. The core package defines tables and `LibraryDatabase`; the
caller passes a `QueryExecutor` (in memory in tests, a file on device).

Regenerate code and the schema snapshot after changing tables:

    cd packages/golpo_core
    fvm dart run build_runner build --delete-conflicting-outputs
    fvm dart run drift_dev schema dump lib/library/db/library_database.dart drift_schemas/

Never edit an exported file in `drift_schemas/`; bump the version and add a
new one.

## Opening and migrating

Open a file-backed database only through the migration runner:
`openLibraryDatabase(path)` from `package:golpo_core/library_db_io.dart`, or
`LibraryMigrationRunner.prepare(path)` for the typed outcome. Never let
drift migrate (`LibraryDatabase` has no `onUpgrade`).

Files next to `library.sqlite`:

- `library.sqlite.pre-migration`: the copy taken before a migration; kept
  after a successful migration until the next successful start.
- `library.sqlite.migrating`: marker present while the database may differ
  from the copy; a start that finds it restores the copy.
- `library.sqlite.pre-migration.tmp`, `library.sqlite.migrating.tmp`,
  `library.sqlite.creating`: partial files, deleted on start.

## Authoring a migration

1. Change the tables, bump `LibraryDatabase.currentSchemaVersion`,
   regenerate and dump the schema snapshot (above).
2. Add `migrations/m000N_<what>.dart` with a `LibraryMigrationStep`
   (`toVersion: N`) and list it in `coreLibraryMigrationSteps`. Write SQL
   exactly as drift creates the new tables; rebuild a table (create new,
   copy, drop, rename, recreate indexes) instead of `ADD COLUMN` when the
   column order must match a new database. Never `BEGIN`, `COMMIT` or
   change `foreign_keys`: the runner does.
3. Add a fixture database of version N-1 under `test/fixtures/db/` with its
   generator, and a test that migrates it and compares the schema with a
   new database (see `test/library/migration_runner_test.dart` and the
   synthetic v0 fixture).

## Registering a feature table

A feature (bookmarks, playback settings, ...) adds its own tables without
touching the core schema. Build a `LibraryFeature` and register it before the
database is opened; its steps run in the same pass as core migrations
(pre-migration copy, one transaction per version, restore on failure).

    final features = LibraryFeatureRegistry()
      ..register(
        LibraryFeature(
          id: 'playback', // stable; table names start with `playback_`
          tables: ['playback_settings'],
          bookTables: {'playback_settings': 'book_id'}, // cascade-checked
          steps: [
            LibraryMigrationStep(
              toVersion: 1, // the feature's own version: 1, 2, 3, no gaps
              name: 'playback_m0001_settings',
              apply: (db) => db.execute(
                'CREATE TABLE playback_settings (book_id TEXT NOT NULL '
                'PRIMARY KEY REFERENCES items (id) ON DELETE CASCADE, '
                'skip_back_s INTEGER NOT NULL)',
              ),
            ),
          ],
          // Optional: data without a foreign key, run inside the delete
          // transaction (a throw cancels the delete).
          // onBookDeleted: (db, bookId) async { ... },
          // Optional: sections for the backup.
          // backupSections: [...],
        ),
      );
    final db = openLibraryDatabase(path, features: features);
    final repo = DriftLibraryRepository(db, features: features);
    features.registerBackupSections(exporter.registry);

- Versions are per feature, in the core table `feature_schema`
  (`feature_id`, `version`), created by the runner when a feature first has
  work; the core `user_version` does not change. Add a step with the next
  `toVersion` to upgrade; never edit a shipped step.
- Reads and writes use `db.customSelect`, `customInsert`, `customUpdate` and
  `customStatement` on the shared `LibraryDatabase`; inside
  `db.transaction` they join it.
- A table that references a book must declare
  `REFERENCES items (id) ON DELETE CASCADE` and be listed in `bookTables`;
  the runner checks this after the last step and rolls back otherwise.
- A step must only create the tables listed in `tables`.
- A database holding a feature this build does not register opens fine and
  the tables stay untouched. A feature stored at a newer version than
  registered is listed in `LibraryOpened.newerFeatures` and disabled for the
  run (hook and backup section skipped); the library still opens.
- See `test/library/sample_feature.dart` and `test/library/registry_test.dart`.
