# Library database

Drift schema v1. The core package defines tables and `LibraryDatabase`; the
caller passes a `QueryExecutor` (in memory in tests, a file on device).

Regenerate code and the schema snapshot after changing tables:

    cd packages/golpo_core
    fvm dart run build_runner build --delete-conflicting-outputs
    fvm dart run drift_dev schema dump lib/library/db/library_database.dart drift_schemas/

Never edit an exported file in `drift_schemas/`; bump the version and add a
new one.
