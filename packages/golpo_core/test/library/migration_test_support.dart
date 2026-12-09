/// Shared helpers for migration runner tests and steps: temp database
/// directories, hashing, kill snapshots and a fault-injecting file system.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:sqlite3/sqlite3.dart';

/// Name of the database file inside a test directory.
const dbName = 'library.sqlite';

/// A runner on the real file system and SQLite, creating databases with a
/// foreground [NativeDatabase].
LibraryMigrationRunner testRunner({
  LibraryMigrations? migrations,
  LibraryFeatureRegistry? features,
  MigrationHook? hook,
  ImportFileSystem? fileSystem,
  int chunkSize = 16 * 1024,
}) => LibraryMigrationRunner(
  fileSystem: fileSystem ?? const IoImportFileSystem(),
  engine: const SqliteMigrationEngine(),
  createDatabase: (path) => LibraryDatabase(NativeDatabase(File(path))),
  migrations: migrations,
  features: features,
  hook: hook,
  chunkSize: chunkSize,
);

/// SHA-256 of the file at [path].
String hashOf(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

/// Names of the files in [dir], sorted.
List<String> filesIn(Directory dir) =>
    [for (final e in dir.listSync()) e.uri.pathSegments.last]..sort();

/// Copies every file in [dir] to a new temp directory: what is on disk if
/// the process were killed now.
Directory snapshot(Directory dir) {
  final copy = Directory.systemTemp.createTempSync('golpo_kill_');
  for (final e in dir.listSync().whereType<File>()) {
    e.copySync('${copy.path}/${e.uri.pathSegments.last}');
  }
  return copy;
}

/// Creates a v1 database at [path] through drift with two books and their
/// positions, then closes it. With [wal] the file is in WAL mode.
Future<void> createV1(String path, {bool wal = false}) async {
  final db = LibraryDatabase(NativeDatabase(File(path)));
  try {
    if (wal) await db.customStatement('PRAGMA journal_mode = WAL');
    final added = DateTime.utc(2026);
    for (final (id, title) in [('book-a', 'Alpha'), ('book-b', 'Beta')]) {
      await db
          .into(db.items)
          .insert(
            ItemsCompanion.insert(
              id: id,
              kind: ItemKind.book,
              title: title,
              addedAt: added,
            ),
          );
      await db
          .into(db.progress)
          .insert(
            ProgressCompanion.insert(
              bookId: id,
              positionMs: Value(title.length * 1000),
            ),
          );
    }
  } finally {
    await db.close();
  }
}

/// `PRAGMA user_version` of [path], read without changing anything.
int userVersionOf(String path) {
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    return db.select('PRAGMA user_version').single.values.single! as int;
  } finally {
    db.close();
  }
}

/// Test-only step v1 -> v2: a new table and a column, with data.
final v1ToV2Step = LibraryMigrationStep(
  toVersion: 2,
  name: 'test_v2_notes',
  apply: (db) async {
    await db.execute(
      'CREATE TABLE notes (id TEXT NOT NULL PRIMARY KEY, book_id TEXT NOT '
      'NULL REFERENCES items (id) ON DELETE CASCADE, body TEXT NOT NULL)',
    );
    await db.execute('ALTER TABLE items ADD COLUMN rating INTEGER NULL');
    await db.execute("UPDATE items SET rating = 5 WHERE id = 'book-a'");
    await db.execute(
      "INSERT INTO notes (id, book_id, body) VALUES ('n1', 'book-a', 'hi')",
    );
  },
);

/// Test-only step v2 -> v3: rewrites rows.
final v2ToV3Step = LibraryMigrationStep(
  toVersion: 3,
  name: 'test_v3_positions',
  apply: (db) async {
    await db.execute('UPDATE progress SET position_ms = position_ms + 1');
  },
);

/// A step that throws after changing data.
LibraryMigrationStep failingStep(int toVersion) => LibraryMigrationStep(
  toVersion: toVersion,
  name: 'test_failing_v$toVersion',
  apply: (db) async {
    await db.execute('DELETE FROM progress');
    throw StateError('step failed on purpose');
  },
);

/// Migrations from v1 to [target] using the test steps.
LibraryMigrations testMigrations({int target = 3, bool failLast = false}) {
  final steps = [v1ToV2Step, v2ToV3Step].where((s) => s.toVersion <= target);
  return LibraryMigrations(
    targetVersion: target,
    steps: failLast
        ? [...steps.where((s) => s.toVersion < target), failingStep(target)]
        : steps,
  );
}

/// [IoImportFileSystem] with injectable faults.
final class FaultyFileSystem implements ImportFileSystem {
  FaultyFileSystem({this.failWritesAfterBytes, this.failRenameTo});

  final ImportFileSystem _io = const IoImportFileSystem();

  /// Writes fail with [ImportIoErrorKind.storageFull] once this many bytes
  /// have been written in total.
  final int? failWritesAfterBytes;

  /// Renames onto a path ending with this fail.
  final String? failRenameTo;

  var _written = 0;

  @override
  Future<ImportEntryInfo?> stat(String path) => _io.stat(path);

  @override
  Future<ChunkReader> openRead(String path) => _io.openRead(path);

  @override
  Future<ChunkWriter> createWrite(String path) async =>
      _FaultyWriter(this, await _io.createWrite(path));

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) =>
      _io.createDirectory(path, recursive: recursive);

  @override
  Future<void> rename(String from, String to) async {
    final suffix = failRenameTo;
    if (suffix != null && to.endsWith(suffix)) {
      throw const ImportIoException(ImportIoErrorKind.other, 'rename failed');
    }
    await _io.rename(from, to);
  }

  @override
  Future<void> delete(String path) => _io.delete(path);

  @override
  Future<List<String>> list(String path) => _io.list(path);

  @override
  Future<String> resolveLinks(String path) => _io.resolveLinks(path);
}

final class _FaultyWriter implements ChunkWriter {
  _FaultyWriter(this._fs, this._inner);

  final FaultyFileSystem _fs;
  final ChunkWriter _inner;

  @override
  Future<void> write(Uint8List buffer, int length) async {
    final limit = _fs.failWritesAfterBytes;
    if (limit != null && _fs._written + length > limit) {
      throw const ImportIoException(
        ImportIoErrorKind.storageFull,
        'No space left on device',
      );
    }
    _fs._written += length;
    await _inner.write(buffer, length);
  }

  @override
  Future<void> flush() => _inner.flush();

  @override
  Future<void> close() => _inner.close();
}
