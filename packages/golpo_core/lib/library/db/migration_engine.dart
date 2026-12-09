/// The SQLite surface the migration runner needs, so it stays pure Dart and
/// failures can be injected in tests. The `sqlite3` implementation lives in
/// `package:golpo_core/library_db_io.dart`.
library;

import 'migrations/library_migration.dart';

/// A read-write connection to a database file used for migrating and
/// checking it.
abstract interface class MigrationConnection implements MigrationContext {
  /// Closes the connection. Closing the last connection of a WAL database
  /// checkpoints it and removes its `-wal` and `-shm` files.
  Future<void> close();
}

/// Opens database files for the runner.
abstract interface class MigrationDatabaseEngine {
  /// Opens [path] read-write. The file must exist.
  Future<MigrationConnection> open(String path);

  /// Reads `PRAGMA user_version` of [path] through a read-only connection,
  /// which never writes the database file itself (SQLite may create the
  /// `-wal` and `-shm` companions of a WAL database).
  Future<int> readUserVersionReadOnly(String path);
}

/// Thrown by a [MigrationDatabaseEngine] when SQLite reports the file is
/// not a database or is malformed.
final class DatabaseCorruptException implements Exception {
  const DatabaseCorruptException(this.message);

  /// SQLite's message, for logs.
  final String message;

  @override
  String toString() => 'DatabaseCorruptException: $message';
}
