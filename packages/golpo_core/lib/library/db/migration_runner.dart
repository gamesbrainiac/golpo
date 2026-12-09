/// Opens the library database file safely: creates it, checks it, migrates
/// it forward with a pre-migration copy, restores that copy on failure, and
/// refuses databases from a newer app.
///
/// ## Files next to the database `<db>` (see [LibraryDbFiles])
///
/// * `<db>.pre-migration.tmp`: the copy while it is being written. Never
///   needed; deleted on every start.
/// * `<db>.pre-migration`: the pre-migration copy, a complete,
///   self-contained SQLite file (the database is checkpointed and closed
///   before copying, so there are no `-wal`/`-shm` companions to copy).
/// * `<db>.migrating`: the marker. It exists exactly while the live database
///   may differ from the copy, and records the versions and the copy's size
///   and SHA-256. Written through `<db>.migrating.tmp` and a rename.
/// * `<db>.creating`: a new database being created; renamed to `<db>` when
///   complete, deleted on start otherwise.
///
/// ## Protocol
///
/// 1. A marker found on start means a migration was interrupted (the app
///    was killed): the copy is verified against the marker and renamed over
///    the database after removing the live `-wal`, `-shm` and `-journal`
///    files; the result is [LibraryMigrationFailed] with
///    [LibraryMigrationFailure.interrupted] and the next start migrates
///    again.
/// 2. The stored version is read from the file header (through a read-only
///    connection when a `-wal` or `-journal` file holds data), never by
///    letting drift open the file.
/// 3. Newer than supported: [LibraryNewerSchema]; nothing is opened or
///    written.
/// 4. Older: checkpoint, `quick_check`, copy (hashed, fsynced, read back and
///    compared), rename the copy into place, write the marker, run each
///    version's steps in one transaction that ends by setting
///    `user_version`, verify (`user_version`, `integrity_check`,
///    `foreign_key_check`), checkpoint and close, then delete the marker
///    (the commit point). Any failure after the marker restores the copy.
/// 5. Current: `quick_check`; on success the copy kept by the last
///    successful migration is deleted (retention: the most recent copy is
///    kept until the next successful start).
///
/// Calls to [LibraryMigrationRunner.prepare] for the same path within one
/// isolate wait for each other. Other isolates or processes must not open
/// the file while it is prepared.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../import/import_file_system.dart';
import 'library_database.dart';
import 'library_feature.dart';
import 'library_open_outcome.dart';
import 'migration_engine.dart';
import 'migrations/library_migration.dart';

/// Names of the files the runner keeps next to the database.
abstract final class LibraryDbFiles {
  /// The pre-migration copy of [db].
  static String backup(String db) => '$db.pre-migration';

  /// The pre-migration copy of [db] while it is being written.
  static String backupTemp(String db) => '$db.pre-migration.tmp';

  /// The migration-in-progress marker of [db].
  static String marker(String db) => '$db.migrating';

  /// The marker of [db] while it is being written.
  static String markerTemp(String db) => '$db.migrating.tmp';

  /// A new database for [db] while it is being created.
  static String creating(String db) => '$db.creating';

  /// SQLite's companion files of a database, as suffixes of its path.
  static const companionSuffixes = ['-wal', '-shm', '-journal'];
}

/// Points at which the runner calls its test hook. Tests throw from the
/// hook to inject a failure, or copy the directory to simulate the process
/// being killed there.
enum MigrationPoint {
  /// A chunk of the copy was written (the copy is incomplete).
  backupChunkCopied,

  /// The copy is complete and fsynced but still has its temporary name.
  backupCopied,

  /// The copy has its final name; no marker yet.
  backupCommitted,

  /// The marker is written; nothing is migrated yet.
  markerWritten,

  /// A version's transaction has begun.
  versionStarted,

  /// A version's steps ran; `user_version` not yet set, not committed.
  versionApplied,

  /// A version's transaction committed.
  versionCommitted,

  /// All checks passed; the marker is still there.
  migrationVerified,

  /// Restoring has begun.
  restoreStarted,

  /// Restoring removed the live companion files.
  restoreCompanionsRemoved,

  /// Restoring renamed the copy over the database; the marker is still
  /// there.
  restoreRenamed,
}

/// Test hook called at each [MigrationPoint].
typedef MigrationHook = FutureOr<void> Function(MigrationPoint point);

/// Prepares the library database file for opening. See the library
/// documentation for the protocol and the files it keeps.
final class LibraryMigrationRunner {
  /// A runner over [fileSystem] and `engine`. `createDatabase` builds a
  /// [LibraryDatabase] on a file path; it is used only to create a new
  /// database. [migrations] defaults to an empty registry at
  /// [LibraryDatabase.currentSchemaVersion]. [features] are the registered
  /// feature-owned tables; their pending steps run in the same pass, under
  /// the same backup and restore, after the core steps (see
  /// `library_feature.dart`).
  LibraryMigrationRunner({
    required ImportFileSystem fileSystem,
    required this._engine,
    required this._createDatabase,
    LibraryMigrations? migrations,
    this._features,
    this._hook,
    this._chunkSize = 64 * 1024,
  }) : _fs = fileSystem,
       _migrations =
           migrations ??
           LibraryMigrations(
             targetVersion: LibraryDatabase.currentSchemaVersion,
           );

  final ImportFileSystem _fs;
  final MigrationDatabaseEngine _engine;
  final LibraryDatabase Function(String path) _createDatabase;
  final LibraryMigrations _migrations;
  final LibraryFeatureRegistry? _features;
  final MigrationHook? _hook;
  final int _chunkSize;

  /// Prepares in progress, per database path, in this isolate.
  static final Map<String, Completer<void>> _running = {};

  /// The schema version this runner migrates to.
  int get targetVersion => _migrations.targetVersion;

  /// Makes the database at [path] ready to open at [targetVersion], or
  /// explains why it cannot be opened. Never throws for a problem with the
  /// files; a second call for the same path waits for the first.
  Future<LibraryOpenOutcome> prepare(String path) async {
    final previous = _running[path];
    final done = Completer<void>();
    _running[path] = done;
    try {
      if (previous != null) await previous.future;
      return await _prepare(path);
    } finally {
      done.complete();
      if (identical(_running[path], done)) _running.remove(path);
    }
  }

  Future<LibraryOpenOutcome> _prepare(String path) async {
    if (await _fs.stat(LibraryDbFiles.marker(path)) != null) {
      final restore = await _restore(path);
      return LibraryMigrationFailed(
        reason: restore.failure ?? LibraryMigrationFailure.interrupted,
        fromVersion: restore.from,
        toVersion: restore.to,
        databaseIntact: restore.failure == null,
      );
    }
    await _quietly(() => _fs.delete(LibraryDbFiles.backupTemp(path)));
    await _quietly(() => _fs.delete(LibraryDbFiles.markerTemp(path)));
    await _deleteWithCompanions(LibraryDbFiles.creating(path));

    final _Probe probe;
    try {
      probe = await _probe(path);
    } on Object {
      return LibraryMigrationFailed(
        reason: LibraryMigrationFailure.openFailed,
        fromVersion: 0,
        toVersion: targetVersion,
        databaseIntact: true,
      );
    }
    switch (probe) {
      case _Missing():
        return _create(path);
      case _NotSqlite():
        return const LibraryCorrupt();
      case _Version(:final version):
        if (version < 0) return LibraryCorrupt(schemaVersion: version);
        if (version > targetVersion) {
          return LibraryNewerSchema(
            foundVersion: version,
            supportedVersion: targetVersion,
          );
        }
        if (version == 0) {
          final bool empty;
          try {
            empty = await _hasNoSchema(path);
          } on Object {
            return const LibraryCorrupt(schemaVersion: 0);
          }
          if (empty) return _create(path);
        }
        final _FeaturePlan features;
        try {
          features = await _planFeatures(path);
        } on DatabaseCorruptException {
          return LibraryCorrupt(schemaVersion: version);
        } on Object {
          return LibraryMigrationFailed(
            reason: LibraryMigrationFailure.openFailed,
            fromVersion: version,
            toVersion: targetVersion,
            databaseIntact: true,
          );
        }
        if (version == targetVersion) {
          return _openCurrent(path, version, features);
        }
        final plan = _migrations.plan(version);
        if (plan == null) {
          return LibraryMigrationFailed(
            reason: LibraryMigrationFailure.noMigrationPath,
            fromVersion: version,
            toVersion: targetVersion,
            databaseIntact: true,
          );
        }
        return _migrate(path, version, plan, features);
    }
  }

  // ---------------------------------------------------------------------
  // Reading the version.

  Future<_Probe> _probe(String path) async {
    final info = await _fs.stat(path);
    if (info == null || (info.isFile && info.sizeBytes == 0)) {
      return const _Missing();
    }
    if (!info.isFile) return const _NotSqlite();
    if (await _holdsData('$path-wal') || await _holdsData('$path-journal')) {
      // The header may be stale: ask SQLite. A read-only connection cannot
      // roll back a hot journal, so fall back to a read-write one, which
      // completes SQLite's own crash recovery.
      try {
        return _Version(await _engine.readUserVersionReadOnly(path));
      } on DatabaseCorruptException {
        return const _NotSqlite();
      } on Object {
        try {
          return _Version(await _withConnection(path, _userVersion));
        } on DatabaseCorruptException {
          return const _NotSqlite();
        }
      }
    }
    final header = await _readPrefix(path, 100);
    if (header.length < 100) return const _NotSqlite();
    for (var i = 0; i < _sqliteMagic.length; i++) {
      if (header[i] != _sqliteMagic[i]) return const _NotSqlite();
    }
    // `PRAGMA user_version` is the big-endian 32-bit integer at offset 60.
    return _Version(ByteData.sublistView(header).getInt32(60));
  }

  Future<bool> _hasNoSchema(String path) async {
    final rows = await _withConnection(
      path,
      (c) => c.select('SELECT count(*) AS n FROM sqlite_master'),
    );
    return rows.single['n'] == 0;
  }

  // ---------------------------------------------------------------------
  // Creating and opening.

  Future<LibraryOpenOutcome> _create(String path) async {
    final temp = LibraryDbFiles.creating(path);
    try {
      final parent = _parentOf(path);
      if (parent != null) await _fs.createDirectory(parent, recursive: true);
      final db = _createDatabase(temp);
      try {
        await db.customSelect('SELECT 1').get();
      } finally {
        await db.close();
      }
      // Registered features get their tables in the new file before it is
      // renamed into place; a failure leaves nothing behind.
      final registry = _features;
      final _FeaturePlan features;
      final attempt = _Attempt();
      if (registry == null || registry.isEmpty) {
        features = _FeaturePlan.none;
      } else {
        features = _planFor(registry, const {});
        if (features.work.isNotEmpty) {
          try {
            await _withConnection(temp, (c) async {
              await c.execute('PRAGMA foreign_keys = OFF');
              await _runFeatureWork(c, features, attempt);
              await c.select('PRAGMA wal_checkpoint(TRUNCATE)');
            });
          } on Object {
            await _deleteWithCompanions(temp);
            return LibraryMigrationFailed(
              reason: attempt.reason,
              fromVersion: 0,
              toVersion: targetVersion,
              databaseIntact: true,
              failedStep: attempt.step,
              failedFeature: attempt.feature,
            );
          }
        }
      }
      // An empty file left at `path` (or its stale companions) is replaced.
      for (final suffix in LibraryDbFiles.companionSuffixes) {
        await _fs.delete('$path$suffix');
      }
      await _fs.rename(temp, path);
      return _opened(0, targetVersion, features, created: true);
    } on Object {
      await _deleteWithCompanions(temp);
      return LibraryMigrationFailed(
        reason: LibraryMigrationFailure.createFailed,
        fromVersion: 0,
        toVersion: targetVersion,
        databaseIntact: true,
      );
    }
  }

  Future<LibraryOpenOutcome> _openCurrent(
    String path,
    int version,
    _FeaturePlan features,
  ) async {
    try {
      if (!await _withConnection(path, _quickCheck)) {
        return LibraryCorrupt(schemaVersion: version);
      }
    } on DatabaseCorruptException {
      return LibraryCorrupt(schemaVersion: version);
    } on Object {
      return LibraryMigrationFailed(
        reason: LibraryMigrationFailure.openFailed,
        fromVersion: version,
        toVersion: version,
        databaseIntact: true,
      );
    }
    // Features with pending steps (a feature's first tables included) are
    // migrated like a core version: copy, marker, transactions, restore.
    if (features.work.isNotEmpty) {
      return _migrate(path, version, const [], features);
    }
    // Retention: the copy kept by the last successful migration goes once
    // the migrated database has opened cleanly again.
    await _quietly(() => _fs.delete(LibraryDbFiles.backup(path)));
    return _opened(version, version, features);
  }

  // ---------------------------------------------------------------------
  // Migrating.

  Future<LibraryOpenOutcome> _migrate(
    String path,
    int from,
    List<List<LibraryMigrationStep>> plan,
    _FeaturePlan features,
  ) async {
    final to = targetVersion;
    LibraryMigrationFailed failed(
      LibraryMigrationFailure reason, {
      bool intact = true,
      String? step,
      String? feature,
    }) => LibraryMigrationFailed(
      reason: reason,
      fromVersion: from,
      toVersion: to,
      databaseIntact: intact,
      failedStep: step,
      failedFeature: feature,
    );

    // Fold the WAL into the main file so a copy of that one file is the
    // whole database, and do not migrate a damaged database.
    try {
      final ok = await _withConnection(path, (c) async {
        final cp = await c.select('PRAGMA wal_checkpoint(TRUNCATE)');
        if (cp.isNotEmpty && cp.single['busy'] != 0) {
          throw const _InUse();
        }
        return _quickCheck(c);
      });
      if (!ok) return LibraryCorrupt(schemaVersion: from);
    } on DatabaseCorruptException {
      return LibraryCorrupt(schemaVersion: from);
    } on _InUse {
      return failed(LibraryMigrationFailure.databaseInUse);
    } on Object {
      return failed(LibraryMigrationFailure.openFailed);
    }
    if (await _holdsData('$path-wal') || await _holdsData('$path-journal')) {
      return failed(LibraryMigrationFailure.databaseInUse);
    }

    // The copy. Until the marker exists the database is untouched.
    final temp = LibraryDbFiles.backupTemp(path);
    final backup = LibraryDbFiles.backup(path);
    final _Fingerprint copy;
    try {
      copy = await _copy(path, temp);
      await _call(MigrationPoint.backupCopied);
      if (await _fingerprint(temp) != copy) throw const _CopyMismatch();
      await _fs.delete(backup);
      await _fs.rename(temp, backup);
      await _call(MigrationPoint.backupCommitted);
      await _writeMarker(path, _Marker(from: from, to: to, copy: copy));
    } on ImportIoException catch (e) {
      await _discardCopy(path);
      return failed(
        e.kind == ImportIoErrorKind.storageFull
            ? LibraryMigrationFailure.insufficientStorage
            : LibraryMigrationFailure.backupFailed,
      );
    } on Object {
      await _discardCopy(path);
      return failed(LibraryMigrationFailure.backupFailed);
    }

    // The marker exists: from here every failure restores the copy.
    MigrationConnection? conn;
    final attempt = _Attempt();
    try {
      await _call(MigrationPoint.markerWritten);
      conn = await _engine.open(path);
      await conn.execute('PRAGMA foreign_keys = OFF');
      var version = from;
      for (final steps in plan) {
        final next = version + 1;
        attempt.reason = LibraryMigrationFailure.stepFailed;
        await conn.execute('BEGIN IMMEDIATE');
        await _call(MigrationPoint.versionStarted);
        for (final step in steps) {
          attempt.step = step.name;
          await step.apply(conn);
        }
        attempt.step = null;
        await _call(MigrationPoint.versionApplied);
        attempt.reason = LibraryMigrationFailure.verificationFailed;
        final violations = await conn.select('PRAGMA foreign_key_check');
        if (violations.isNotEmpty) throw const _CheckFailed();
        await conn.execute('PRAGMA user_version = $next');
        await conn.execute('COMMIT');
        version = next;
        attempt.reason = LibraryMigrationFailure.stepFailed;
        await _call(MigrationPoint.versionCommitted);
      }
      await _runFeatureWork(conn, features, attempt);
      attempt.reason = LibraryMigrationFailure.verificationFailed;
      await _verify(conn, to);
      await _call(MigrationPoint.migrationVerified);
      await conn.select('PRAGMA wal_checkpoint(TRUNCATE)');
      final open = conn;
      conn = null;
      await open.close();
      // The commit point.
      await _fs.delete(LibraryDbFiles.marker(path));
    } on Object {
      if (conn != null) {
        final open = conn;
        await _quietly(() => open.execute('ROLLBACK'));
        await _quietly(open.close);
      }
      final restore = await _restore(path);
      return failed(
        restore.failure ?? attempt.reason,
        intact: restore.failure == null,
        step: attempt.step,
        feature: attempt.feature,
      );
    }
    return _opened(from, to, features);
  }

  /// Removes a copy that never got its marker (the database is untouched).
  Future<void> _discardCopy(String path) async {
    await _quietly(() => _fs.delete(LibraryDbFiles.backupTemp(path)));
    await _quietly(() => _fs.delete(LibraryDbFiles.markerTemp(path)));
    if (await _fs.stat(LibraryDbFiles.marker(path)) == null) {
      await _quietly(() => _fs.delete(LibraryDbFiles.backup(path)));
    }
  }

  Future<void> _verify(MigrationConnection c, int to) async {
    if (await _userVersion(c) != to) throw const _CheckFailed();
    final integrity = await c.select('PRAGMA integrity_check');
    if (integrity.length != 1 || integrity.single.values.single != 'ok') {
      throw const _CheckFailed();
    }
    if ((await c.select('PRAGMA foreign_key_check')).isNotEmpty) {
      throw const _CheckFailed();
    }
  }

  // ---------------------------------------------------------------------
  // Feature-owned tables.

  /// What the registered features still have to run on the database at
  /// [path], and which are newer than registered.
  Future<_FeaturePlan> _planFeatures(String path) async {
    final registry = _features;
    if (registry == null || registry.isEmpty) return _FeaturePlan.none;
    final stored = await _withConnection(path, _storedFeatureVersions);
    return _planFor(registry, stored);
  }

  static Future<Map<String, int>> _storedFeatureVersions(
    MigrationContext c,
  ) async {
    final tables = await c.select(
      "SELECT 1 AS x FROM sqlite_master WHERE type = 'table' AND name = ?",
      [featureSchemaTable],
    );
    if (tables.isEmpty) return {};
    final rows = await c.select(
      'SELECT feature_id, version FROM $featureSchemaTable',
    );
    return {
      for (final r in rows) r['feature_id']! as String: r['version']! as int,
    };
  }

  static _FeaturePlan _planFor(
    LibraryFeatureRegistry registry,
    Map<String, int> stored,
  ) {
    final work = <_FeatureWork>[];
    final newer = <LibraryFeatureNewer>[];
    for (final feature in registry.features) {
      final from = stored[feature.id] ?? 0;
      final latest = feature.latestVersion;
      if (from > latest) {
        newer.add(
          LibraryFeatureNewer(
            featureId: feature.id,
            foundVersion: from,
            supportedVersion: latest,
          ),
        );
      } else if (from < latest) {
        work.add(
          _FeatureWork(feature, [
            for (var v = from + 1; v <= latest; v++)
              [
                for (final s in feature.steps)
                  if (s.toVersion == v) s,
              ],
          ]),
        );
      }
    }
    return _FeaturePlan(work, newer);
  }

  /// Runs the pending feature steps on [c]: one transaction per feature
  /// version holding its steps and the `feature_schema` update. Progress is
  /// recorded in [attempt] so a failure can name the feature and step.
  Future<void> _runFeatureWork(
    MigrationContext c,
    _FeaturePlan plan,
    _Attempt attempt,
  ) async {
    for (final work in plan.work) {
      final feature = work.feature;
      final declared = feature.tables.toSet();
      for (final steps in work.versions) {
        attempt
          ..reason = LibraryMigrationFailure.stepFailed
          ..feature = feature.id
          ..step = null;
        await c.execute('BEGIN IMMEDIATE');
        await _call(MigrationPoint.versionStarted);
        await c.execute(
          'CREATE TABLE IF NOT EXISTS $featureSchemaTable ('
          'feature_id TEXT NOT NULL PRIMARY KEY, '
          'version INTEGER NOT NULL)',
        );
        final before = await _tableNames(c);
        for (final step in steps) {
          attempt.step = step.name;
          await step.apply(c);
        }
        attempt
          ..step = null
          ..reason = LibraryMigrationFailure.verificationFailed;
        final created = (await _tableNames(c)).difference(before);
        if (!declared.containsAll(created)) throw const _CheckFailed();
        if (identical(steps, work.versions.last)) {
          await _verifyFeatureTables(c, feature);
        }
        await _call(MigrationPoint.versionApplied);
        if ((await c.select('PRAGMA foreign_key_check')).isNotEmpty) {
          throw const _CheckFailed();
        }
        await c.execute(
          'INSERT OR REPLACE INTO $featureSchemaTable (feature_id, version) '
          'VALUES (?, ?)',
          [feature.id, steps.first.toVersion],
        );
        await c.execute('COMMIT');
        attempt.reason = LibraryMigrationFailure.stepFailed;
        await _call(MigrationPoint.versionCommitted);
      }
    }
    attempt.feature = null;
  }

  static Future<Set<String>> _tableNames(MigrationContext c) async => {
    for (final r in await c.select(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name NOT LIKE 'sqlite_%'",
    ))
      r['name']! as String,
  };

  /// Checks that every declared table exists and every `bookTables` entry
  /// has a real `REFERENCES items (id) ON DELETE CASCADE` foreign key.
  static Future<void> _verifyFeatureTables(
    MigrationContext c,
    LibraryFeature feature,
  ) async {
    final existing = await _tableNames(c);
    if (!existing.containsAll(feature.tables)) throw const _CheckFailed();
    for (final MapEntry(key: table, value: column)
        in feature.bookTables.entries) {
      final keys = await c.select('PRAGMA foreign_key_list("$table")');
      final cascades = keys.any(
        (k) =>
            k['from'] == column &&
            k['table'] == 'items' &&
            k['to'] == 'id' &&
            (k['on_delete'] as String?)?.toUpperCase() == 'CASCADE',
      );
      if (!cascades) throw const _CheckFailed();
    }
  }

  /// The success outcome, noting which features ran and which are newer;
  /// newer ones are disabled in the registry for this run.
  LibraryOpened _opened(
    int from,
    int to,
    _FeaturePlan features, {
    bool created = false,
  }) {
    _features?.markNewer(features.newer);
    return LibraryOpened(
      fromVersion: from,
      toVersion: to,
      created: created,
      migratedFeatures: [for (final w in features.work) w.feature.id],
      newerFeatures: features.newer,
    );
  }

  // ---------------------------------------------------------------------
  // Restoring.

  /// Puts the pre-migration copy back. Idempotent: safe to repeat after
  /// being interrupted at any point, because the marker goes last.
  Future<_Restore> _restore(String path) async {
    final marker = await _readMarker(path);
    final from = marker?.from ?? 0;
    final to = marker?.to ?? 0;
    _Restore fail(LibraryMigrationFailure f) =>
        _Restore(failure: f, from: from, to: to);
    try {
      await _call(MigrationPoint.restoreStarted);
      final backup = LibraryDbFiles.backup(path);
      if (await _fs.stat(backup) != null) {
        final matches = marker != null
            ? await _fingerprint(backup) == marker.copy
            : await _startsWithMagic(backup);
        if (!matches) return fail(LibraryMigrationFailure.backupDamaged);
        // The live companions belong to the migrated file; replaying them
        // onto the copy would corrupt it, so they go first.
        for (final suffix in LibraryDbFiles.companionSuffixes) {
          await _fs.delete('$path$suffix');
        }
        await _call(MigrationPoint.restoreCompanionsRemoved);
        await _fs.rename(backup, path);
        await _call(MigrationPoint.restoreRenamed);
      } else {
        // Either an earlier restore got as far as the rename, or the copy
        // is lost. Only the recorded fingerprint can tell.
        final current = marker == null || await _fs.stat(path) == null
            ? null
            : await _fingerprint(path);
        if (current == null || current != marker!.copy) {
          return fail(LibraryMigrationFailure.backupMissing);
        }
        for (final suffix in LibraryDbFiles.companionSuffixes) {
          await _fs.delete('$path$suffix');
        }
      }
      await _fs.delete(LibraryDbFiles.marker(path));
      return _Restore(failure: null, from: from, to: to);
    } on Object {
      return fail(LibraryMigrationFailure.restoreFailed);
    }
  }

  // ---------------------------------------------------------------------
  // Marker.

  Future<void> _writeMarker(String path, _Marker marker) async {
    final temp = LibraryDbFiles.markerTemp(path);
    await _fs.delete(temp);
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(marker.toJson())));
    final writer = await _fs.createWrite(temp);
    try {
      await writer.write(bytes, bytes.length);
      await writer.flush();
    } finally {
      await writer.close();
    }
    await _fs.rename(temp, LibraryDbFiles.marker(path));
  }

  /// The marker, or null when it cannot be read or parsed.
  Future<_Marker?> _readMarker(String path) async {
    try {
      final bytes = await _readPrefix(LibraryDbFiles.marker(path), 64 * 1024);
      return _Marker.fromJson(jsonDecode(utf8.decode(bytes)));
    } on Object {
      return null;
    }
  }

  // ---------------------------------------------------------------------
  // Files.

  /// Copies [from] to the new file [to] in chunks, fsyncs it and returns
  /// the size and SHA-256 of what was copied.
  Future<_Fingerprint> _copy(String from, String to) async {
    final reader = await _fs.openRead(from);
    ChunkWriter? writer;
    try {
      writer = await _fs.createWrite(to);
      final digest = _DigestSink();
      final hash = sha256.startChunkedConversion(digest);
      final buffer = Uint8List(_chunkSize);
      var total = 0;
      while (true) {
        final n = await reader.readInto(buffer, _chunkSize);
        if (n == 0) break;
        await writer.write(buffer, n);
        hash.add(Uint8List.sublistView(buffer, 0, n));
        total += n;
        await _call(MigrationPoint.backupChunkCopied);
      }
      await writer.flush();
      hash.close();
      return _Fingerprint(total, digest.value.toString());
    } finally {
      await _quietly(() async => writer?.close());
      await _quietly(reader.close);
    }
  }

  Future<_Fingerprint> _fingerprint(String path) async {
    final reader = await _fs.openRead(path);
    try {
      final digest = _DigestSink();
      final hash = sha256.startChunkedConversion(digest);
      final buffer = Uint8List(_chunkSize);
      var total = 0;
      while (true) {
        final n = await reader.readInto(buffer, _chunkSize);
        if (n == 0) break;
        hash.add(Uint8List.sublistView(buffer, 0, n));
        total += n;
      }
      hash.close();
      return _Fingerprint(total, digest.value.toString());
    } finally {
      await _quietly(reader.close);
    }
  }

  Future<Uint8List> _readPrefix(String path, int max) async {
    final reader = await _fs.openRead(path);
    try {
      final buffer = Uint8List(max);
      var filled = 0;
      while (filled < max) {
        final chunk = Uint8List(max - filled);
        final n = await reader.readInto(chunk, chunk.length);
        if (n == 0) break;
        buffer.setRange(filled, filled + n, chunk);
        filled += n;
      }
      return Uint8List.sublistView(buffer, 0, filled);
    } finally {
      await _quietly(reader.close);
    }
  }

  Future<bool> _startsWithMagic(String path) async {
    final header = await _readPrefix(path, _sqliteMagic.length);
    if (header.length < _sqliteMagic.length) return false;
    for (var i = 0; i < _sqliteMagic.length; i++) {
      if (header[i] != _sqliteMagic[i]) return false;
    }
    return true;
  }

  Future<bool> _holdsData(String path) async {
    final info = await _fs.stat(path);
    return info != null && info.sizeBytes > 0;
  }

  Future<void> _deleteWithCompanions(String path) async {
    await _quietly(() => _fs.delete(path));
    for (final suffix in LibraryDbFiles.companionSuffixes) {
      await _quietly(() => _fs.delete('$path$suffix'));
    }
  }

  // ---------------------------------------------------------------------
  // SQLite helpers.

  Future<T> _withConnection<T>(
    String path,
    Future<T> Function(MigrationConnection c) body,
  ) async {
    final c = await _engine.open(path);
    try {
      return await body(c);
    } finally {
      await c.close();
    }
  }

  static Future<int> _userVersion(MigrationContext c) async {
    final rows = await c.select('PRAGMA user_version');
    return rows.single.values.single! as int;
  }

  static Future<bool> _quickCheck(MigrationContext c) async {
    final rows = await c.select('PRAGMA quick_check');
    return rows.length == 1 && rows.single.values.single == 'ok';
  }

  Future<void> _call(MigrationPoint point) async {
    final hook = _hook;
    if (hook != null) await hook(point);
  }
}

/// The 16-byte header every SQLite database file starts with.
const List<int> _sqliteMagic = [
  0x53, 0x51, 0x4c, 0x69, 0x74, 0x65, 0x20, 0x66, // "SQLite f"
  0x6f, 0x72, 0x6d, 0x61, 0x74, 0x20, 0x33, 0x00, // "ormat 3\0"
];

String? _parentOf(String path) {
  final i = path.lastIndexOf(RegExp(r'[/\\]'));
  return i <= 0 ? null : path.substring(0, i);
}

Future<void> _quietly(Future<void> Function() action) async {
  try {
    await action();
  } on Object {
    // Best-effort cleanup; the caller's outcome already says what failed.
  }
}

sealed class _Probe {
  const _Probe();
}

final class _Missing extends _Probe {
  const _Missing();
}

final class _NotSqlite extends _Probe {
  const _NotSqlite();
}

final class _Version extends _Probe {
  const _Version(this.version);
  final int version;
}

final class _Fingerprint {
  const _Fingerprint(this.bytes, this.sha256);
  final int bytes;
  final String sha256;

  @override
  bool operator ==(Object other) =>
      other is _Fingerprint && other.bytes == bytes && other.sha256 == sha256;

  @override
  int get hashCode => Object.hash(bytes, sha256);
}

final class _Marker {
  const _Marker({required this.from, required this.to, required this.copy});

  static _Marker fromJson(Object? json) {
    final map = json! as Map<String, Object?>;
    if (map['format'] != 1) throw const FormatException('marker format');
    return _Marker(
      from: map['from']! as int,
      to: map['to']! as int,
      copy: _Fingerprint(map['bytes']! as int, map['sha256']! as String),
    );
  }

  final int from;
  final int to;
  final _Fingerprint copy;

  Map<String, Object?> toJson() => {
    'format': 1,
    'from': from,
    'to': to,
    'bytes': copy.bytes,
    'sha256': copy.sha256,
  };
}

final class _Restore {
  const _Restore({required this.failure, required this.from, required this.to});
  final LibraryMigrationFailure? failure;
  final int from;
  final int to;
}

final class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

/// Where a migration attempt is, so a failure can name its step and feature.
final class _Attempt {
  LibraryMigrationFailure reason = LibraryMigrationFailure.stepFailed;
  String? step;
  String? feature;
}

final class _FeatureWork {
  const _FeatureWork(this.feature, this.versions);
  final LibraryFeature feature;

  /// One list of steps per pending feature version, ascending.
  final List<List<LibraryMigrationStep>> versions;
}

final class _FeaturePlan {
  const _FeaturePlan(this.work, this.newer);
  static const none = _FeaturePlan([], []);
  final List<_FeatureWork> work;
  final List<LibraryFeatureNewer> newer;
}

final class _InUse implements Exception {
  const _InUse();
}

final class _CopyMismatch implements Exception {
  const _CopyMismatch();
}

final class _CheckFailed implements Exception {
  const _CheckFailed();
}
