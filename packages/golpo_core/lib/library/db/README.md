# Library database

Drift schema v1. The core package defines tables and `LibraryDatabase`; the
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
