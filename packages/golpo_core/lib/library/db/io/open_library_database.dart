/// Opening the file-backed library database through the migration runner.
library;

import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import '../../import/io/io_import_file_system.dart';
import '../library_database.dart';
import '../library_feature.dart';
import '../library_open_outcome.dart';
import '../migration_runner.dart';
import '../migrations/core_migrations.dart';
import '../migrations/library_migration.dart';
import 'sqlite_migration_engine.dart';

/// Builds the executor for the database file; defaults to
/// [NativeDatabase.createInBackground].
typedef LibraryExecutorFactory = QueryExecutor Function(File file);

QueryExecutor _background(File file) => NativeDatabase.createInBackground(file);

/// A [LibraryMigrationRunner] on `dart:io` and `package:sqlite3`, migrating
/// with [migrations] (default: the core steps) and creating new databases
/// with [executor].
LibraryMigrationRunner ioLibraryMigrationRunner({
  LibraryMigrations? migrations,
  LibraryFeatureRegistry? features,
  LibraryExecutorFactory executor = _background,
}) => LibraryMigrationRunner(
  fileSystem: const IoImportFileSystem(),
  engine: const SqliteMigrationEngine(),
  createDatabase: (path) => _NewLibraryDatabase(executor(File(path))),
  migrations: migrations ?? coreLibraryMigrations(),
  features: features,
);

/// The library database at [path], prepared by the migration runner when it
/// is first used.
///
/// The drop-in replacement for `LibraryDatabase(NativeDatabase(File(path)))`
/// (one line in the app's database provider). The first query waits for the
/// runner; when the outcome is not [LibraryOpened] every query fails with a
/// [LibraryOpenException] carrying the outcome, which the recovery screen
/// shows; closing such a database succeeds. The outcome is not retried:
/// build a new database (for example by invalidating the provider) to try
/// again. Call [LibraryMigrationRunner.prepare] first to get the outcome
/// without a query.
///
/// [features] are the registered feature-owned tables (see
/// `LibraryFeatureRegistry`); it is ignored when [runner] is given, which
/// carries its own.
LibraryDatabase openLibraryDatabase(
  String path, {
  LibraryMigrationRunner? runner,
  LibraryFeatureRegistry? features,
  LibraryExecutorFactory executor = _background,
}) {
  final prepared =
      runner ??
      ioLibraryMigrationRunner(features: features, executor: executor);
  return LibraryDatabase(
    _PreparedExecutor(() async {
      final outcome = await prepared.prepare(path);
      if (outcome is! LibraryOpened) throw LibraryOpenException(outcome);
      return executor(File(path));
    }),
  );
}

/// A [LazyDatabase] whose [close] succeeds when preparing failed (drift's
/// would rethrow the open error).
final class _PreparedExecutor extends LazyDatabase {
  _PreparedExecutor(super.opener);

  @override
  Future<void> close() async {
    try {
      await super.close();
    } on LibraryOpenException {
      // Never opened: nothing to close.
    }
  }
}

/// The database the runner creates a new file with. Its own type keeps
/// drift's debug warning about two instances of one database class quiet:
/// it never shares a file or executor with the app's instance.
final class _NewLibraryDatabase extends LibraryDatabase {
  _NewLibraryDatabase(super.executor);
}
