/// The `dart:io` and `package:sqlite3` side of the library database: the
/// migration engine and opening the database file through the migration
/// runner.
///
/// Kept out of `package:golpo_core/golpo_core.dart` so the pure core does not
/// pull in `dart:io`. The app opens its database with [openLibraryDatabase].
library;

export 'library/db/io/open_library_database.dart';
export 'library/db/io/sqlite_migration_engine.dart';
