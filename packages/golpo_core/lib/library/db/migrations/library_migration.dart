/// Numbered schema migration steps and the ordered registry the
/// [LibraryMigrationRunner] runs them from.
///
/// A step moves the database from `toVersion - 1` to [LibraryMigrationStep]
/// `.toVersion`. Several steps may target the same version (the core schema
/// plus feature-owned tables registered by other features); they run in
/// registration order inside one transaction that also sets
/// `PRAGMA user_version`. See `lib/library/db/README.md` for authoring rules.
library;

import 'dart:async';

/// The SQL surface a migration step runs against.
///
/// The runner opens the file with foreign key enforcement off (so table
/// rebuilds work) and wraps each version in a transaction; a step must not
/// issue `BEGIN`, `COMMIT`, `ROLLBACK` or `PRAGMA foreign_keys`.
abstract interface class MigrationContext {
  /// Runs one statement that returns no rows.
  Future<void> execute(String sql, [List<Object?> parameters = const []]);

  /// Runs a query and returns its rows as column-name maps.
  Future<List<Map<String, Object?>>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]);
}

/// One numbered migration step.
final class LibraryMigrationStep {
  /// A step that brings the schema to [toVersion].
  const LibraryMigrationStep({
    required this.toVersion,
    required this.name,
    required this.apply,
  }) : assert(toVersion >= 1, 'Schema versions start at 1.');

  /// Schema version after this step; it runs on a `toVersion - 1` database.
  final int toVersion;

  /// Stable, non-sensitive name (for example `m0002_bookmarks`), reported
  /// to the recovery UI when the step fails.
  final String name;

  /// Applies the step. Throwing aborts the migration and restores the
  /// pre-migration copy.
  final Future<void> Function(MigrationContext db) apply;

  /// Schema version this step starts from.
  int get fromVersion => toVersion - 1;

  @override
  String toString() => 'LibraryMigrationStep($name -> v$toVersion)';
}

/// The ordered set of migration steps up to [targetVersion].
///
/// The core steps come first; features add theirs with [add] before the
/// database is opened (task 1.17 builds the feature registration API on
/// this). Steps for one version run in the order they were added.
final class LibraryMigrations {
  /// A registry migrating up to [targetVersion], starting with [steps].
  LibraryMigrations({
    required this.targetVersion,
    Iterable<LibraryMigrationStep> steps = const [],
  }) {
    steps.forEach(add);
  }

  /// The schema version the app supports and migrates to.
  final int targetVersion;

  final List<LibraryMigrationStep> _steps = [];

  /// Registered steps in registration order.
  List<LibraryMigrationStep> get steps => List.unmodifiable(_steps);

  /// Adds [step]. Fails for a step beyond [targetVersion] or a duplicate
  /// name.
  void add(LibraryMigrationStep step) {
    if (step.toVersion > targetVersion) {
      throw ArgumentError.value(
        step,
        'step',
        'targets v${step.toVersion}, beyond the supported v$targetVersion',
      );
    }
    if (_steps.any((s) => s.name == step.name)) {
      throw ArgumentError.value(step.name, 'step', 'is already registered');
    }
    _steps.add(step);
  }

  /// The steps for each version after [fromVersion] up to [targetVersion],
  /// one list per version in ascending order, or null when some version in
  /// between has no step (no migration path).
  List<List<LibraryMigrationStep>>? plan(int fromVersion) {
    final plan = <List<LibraryMigrationStep>>[];
    for (var v = fromVersion + 1; v <= targetVersion; v++) {
      final forVersion = [
        for (final s in _steps)
          if (s.toVersion == v) s,
      ];
      if (forVersion.isEmpty) return null;
      plan.add(forVersion);
    }
    return plan;
  }
}
