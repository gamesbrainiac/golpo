/// [MigrationDatabaseEngine] on `package:sqlite3`.
library;

import 'package:sqlite3/sqlite3.dart';

import '../migration_engine.dart';

/// SQLite result codes meaning "not a database" or "malformed".
const _corruptCodes = {11, 26}; // SQLITE_CORRUPT, SQLITE_NOTADB

/// Opens database files with `package:sqlite3` (the library drift's
/// `NativeDatabase` uses), mapping corruption to
/// [DatabaseCorruptException].
final class SqliteMigrationEngine implements MigrationDatabaseEngine {
  const SqliteMigrationEngine();

  @override
  Future<MigrationConnection> open(String path) async => _SqliteConnection(
    _guard(() => sqlite3.open(path, mode: OpenMode.readWrite)),
  );

  @override
  Future<int> readUserVersionReadOnly(String path) async {
    final db = _guard(() => sqlite3.open(path, mode: OpenMode.readOnly));
    try {
      final version = _guard(
        () => db.select('PRAGMA user_version').single.values.single! as int,
      );
      return version;
    } finally {
      db.close();
    }
  }
}

final class _SqliteConnection implements MigrationConnection {
  _SqliteConnection(this._db) {
    // Wait briefly instead of failing at once if another connection holds a
    // lock for a moment.
    _db.execute('PRAGMA busy_timeout = 2000');
  }

  final Database _db;

  @override
  Future<void> execute(
    String sql, [
    List<Object?> parameters = const [],
  ]) async => _guard(() => _db.execute(sql, parameters));

  @override
  Future<List<Map<String, Object?>>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]) async => _guard(
    () => [
      for (final row in _db.select(sql, parameters))
        Map<String, Object?>.of(row),
    ],
  );

  @override
  Future<void> close() async => _db.close();
}

T _guard<T>(T Function() action) {
  try {
    return action();
  } on SqliteException catch (e) {
    if (_corruptCodes.contains(e.resultCode)) {
      throw DatabaseCorruptException(e.message);
    }
    rethrow;
  }
}
