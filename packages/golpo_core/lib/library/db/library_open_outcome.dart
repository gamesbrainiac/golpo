/// What happened when the library database file was prepared for opening.
library;

import 'library_feature.dart';

/// The result of `LibraryMigrationRunner.prepare`.
sealed class LibraryOpenOutcome {
  const LibraryOpenOutcome();
}

/// The file is at the current schema and may be opened.
final class LibraryOpened extends LibraryOpenOutcome {
  const LibraryOpened({
    required this.fromVersion,
    required this.toVersion,
    this.created = false,
    this.migratedFeatures = const [],
    this.newerFeatures = const [],
  });

  /// Schema version found on disk (0 for a new database).
  final int fromVersion;

  /// Schema version now on disk.
  final int toVersion;

  /// True when there was no database and a new one was created.
  final bool created;

  /// Ids of the features whose steps ran (a feature's first tables
  /// included), in registration order.
  final List<String> migratedFeatures;

  /// Features whose stored version is newer than this build registers. They
  /// are left untouched and disabled for this run; the library is open.
  final List<LibraryFeatureNewer> newerFeatures;

  /// True when migration steps ran (core or feature).
  bool get migrated =>
      !created && (fromVersion != toVersion || migratedFeatures.isNotEmpty);

  @override
  String toString() =>
      'LibraryOpened(v$fromVersion -> v$toVersion'
      '${created ? ', created' : ''})';
}

/// The database was written by a newer app. It was not opened, changed,
/// downgraded or deleted; the user should update the app.
final class LibraryNewerSchema extends LibraryOpenOutcome {
  const LibraryNewerSchema({
    required this.foundVersion,
    required this.supportedVersion,
  });

  /// Version stored in the file.
  final int foundVersion;

  /// Highest version this app understands.
  final int supportedVersion;

  @override
  String toString() =>
      'LibraryNewerSchema(found v$foundVersion, supported v$supportedVersion)';
}

/// Why a migration did not complete. Safe to show or log: it never carries
/// paths or library content.
enum LibraryMigrationFailure {
  /// Not enough free space to copy the database before migrating; nothing
  /// was changed.
  insufficientStorage,

  /// The pre-migration copy could not be written or did not read back
  /// identically; nothing was changed.
  backupFailed,

  /// Another connection still had the database open; nothing was changed.
  databaseInUse,

  /// The database could not be opened to check it before migrating; nothing
  /// was changed.
  openFailed,

  /// No migration step leads from the stored version to the current one;
  /// nothing was changed.
  noMigrationPath,

  /// A migration step threw.
  stepFailed,

  /// The migrated database failed its checks (version, integrity, foreign
  /// keys).
  verificationFailed,

  /// A previous migration was interrupted (the app was killed); detected on
  /// this start.
  interrupted,

  /// Restoring was needed but the pre-migration copy does not match what
  /// was recorded; the files were left exactly as found.
  backupDamaged,

  /// Restoring was needed but the pre-migration copy is gone; the files were
  /// left exactly as found.
  backupMissing,

  /// Restoring the pre-migration copy failed part way (an I/O error); the
  /// marker and the copy are kept and the next start tries again.
  restoreFailed,

  /// A new, empty database could not be created; nothing was left behind.
  createFailed,
}

/// A migration did not complete. When [databaseIntact] is true the database
/// file is byte-identical to before the attempt (restored from the
/// pre-migration copy, or never touched); the app starts in read-only
/// recovery mode and the next start tries again.
final class LibraryMigrationFailed extends LibraryOpenOutcome {
  const LibraryMigrationFailed({
    required this.reason,
    required this.fromVersion,
    required this.toVersion,
    required this.databaseIntact,
    this.failedStep,
    this.failedFeature,
  });

  /// What went wrong.
  final LibraryMigrationFailure reason;

  /// Version before the attempt (0 when unknown).
  final int fromVersion;

  /// Version the attempt was migrating to (0 when unknown).
  final int toVersion;

  /// Whether the original database is in place.
  final bool databaseIntact;

  /// Name of the step that threw, for [LibraryMigrationFailure.stepFailed].
  final String? failedStep;

  /// Id of the feature whose step or check failed; null for a core failure.
  final String? failedFeature;

  @override
  String toString() =>
      'LibraryMigrationFailed(${reason.name}, v$fromVersion -> v$toVersion, '
      'intact: $databaseIntact${failedFeature == null ? '' : ', feature $failedFeature'}${failedStep == null ? '' : ', $failedStep'})';
}

/// The database file is not a readable SQLite database or fails its
/// integrity check. It was not deleted or changed; the recovery mode
/// decides what to offer.
final class LibraryCorrupt extends LibraryOpenOutcome {
  const LibraryCorrupt({this.schemaVersion});

  /// Version stored in the file, when it could be read.
  final int? schemaVersion;

  @override
  String toString() => 'LibraryCorrupt(v$schemaVersion)';
}

/// Thrown by a database opened through the runner when preparing the file
/// did not end in [LibraryOpened].
final class LibraryOpenException implements Exception {
  const LibraryOpenException(this.outcome);

  /// Why the database cannot be opened.
  final LibraryOpenOutcome outcome;

  @override
  String toString() => 'LibraryOpenException($outcome)';
}
