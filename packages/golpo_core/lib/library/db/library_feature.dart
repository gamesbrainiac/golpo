/// The registration API through which other features add their own tables to
/// the library database (bookmarks, playback settings, companion-text links).
///
/// A feature supplies a [LibraryFeature] to a [LibraryFeatureRegistry]
/// before the database is opened. The registry is handed to the migration
/// runner (`openLibraryDatabase(path, features: registry)`), to the
/// repository (`DriftLibraryRepository(db, features: registry)`) and to the
/// backup exporter (`registry.registerBackupSections(exporter.registry)`).
///
/// ## Decisions
///
/// * **Versions.** Each feature has its own schema version, counted from 1
///   and stored in the core bookkeeping table `feature_schema`
///   (`feature_id`, `version`), separate from the core `PRAGMA user_version`.
///   The runner creates that table the first time a feature has work, inside
///   the feature's own transaction, so the core schema version is unchanged
///   and features can be added and upgraded independently.
/// * **Same guarantees as core steps.** Pending feature steps run in the
///   same pass as core steps: after the pre-migration copy and marker, one
///   transaction per feature version (steps plus the `feature_schema`
///   update), restore of the copy on any failure, typed outcomes. A feature
///   that appears for the first time on an existing library is migrated from
///   version 0 the same way.
/// * **DDL is the feature's own.** Steps are raw SQL through the runner's
///   [MigrationContext]; drift's generated schema stays the core's. The
///   feature reads and writes its tables with `customSelect`,
///   `customInsert`, `customUpdate` and `customStatement` on the shared
///   `LibraryDatabase`, which join an open `db.transaction`.
/// * **Deleting a book.** Declare each table that references a book in
///   [LibraryFeature.bookTables] and give it a real
///   `REFERENCES items (id) ON DELETE CASCADE` foreign key; the runner checks
///   the declaration against the database after the feature's last step and
///   rolls the migration back when it does not hold. Data that cannot use a
///   foreign key is removed by [LibraryFeature.onBookDeleted], which the
///   repository runs inside the delete transaction (for every book removed,
///   including books inside a deleted folder) before the rows are removed; a
///   throwing hook cancels the delete.
/// * **Features this build does not know.** Their tables and
///   `feature_schema` rows are never touched. A feature whose stored version
///   is newer than the registered one is reported in
///   `LibraryOpened.newerFeatures` and disabled for this run (no hook, no
///   backup section, no steps); the library itself still opens. Its foreign
///   keys keep cascading.
library;

import '../backup/backup_section.dart';
import 'library_database.dart';
import 'migrations/library_migration.dart';

/// Core table names (and the bookkeeping table) a feature must not use.
const Set<String> coreLibraryTableNames = {
  'acquisition_attempts',
  'companion_texts',
  'text_chapter_matches',
  'text_correction_points',
  'text_heard_points',
  'text_reading_positions',
  'items',
  'recent_searches',
  'downloads',
  'download_files',
  'play_queue',
  'book_details',
  'played_stretches',
  'heard_before_answers',
  'book_summaries',
  'chapter_names',
  'joined_names',
  'audio_text_map_books',
  'audio_text_maps',
  'heard_pieces',
  'book_parts',
  'linked_grants',
  'chapters',
  'progress',
  'settings',
  featureSchemaTable,
};

/// The core bookkeeping table holding each feature's schema version.
const String featureSchemaTable = 'feature_schema';

/// Runs inside the repository's delete transaction for each book that is
/// about to be removed. Queries on [db] join that transaction. Throwing
/// cancels the delete.
typedef BookDeletedHook = Future<void> Function(
  LibraryDatabase db,
  String bookId,
);

/// Part of a book's timeline that moves to another book (bind and unbind):
/// rows of [fromBookId] whose position is in `[fromStartMs, fromEndMs)`
/// (open-ended when [fromEndMs] is null) now belong to [toBookId] at their
/// old position plus [offsetMs].
final class TimelineMove {
  const TimelineMove({
    required this.fromBookId,
    required this.toBookId,
    required this.fromStartMs,
    required this.fromEndMs,
    required this.offsetMs,
  });

  final String fromBookId;
  final String toBookId;
  final int fromStartMs;
  final int? fromEndMs;
  final int offsetMs;
}

/// Runs inside the bind or unbind transaction, after the receiving book
/// exists and before the giving book is removed. Throwing cancels the whole
/// change.
typedef TimelineMovedHook = Future<void> Function(
  LibraryDatabase db,
  TimelineMove move,
);

/// Gives every position of the feature on the timeline of [bookId] its new
/// value, [map] of the old one: the book lost all but one of its copies
/// (`BookCopyKeeper`). Runs inside that transaction; throwing cancels it.
typedef PositionsMappedHook = Future<void> Function(
  LibraryDatabase db,
  String bookId,
  int Function(int positionMs) map,
);

final _featureId = RegExp(r'^[a-z][a-z0-9]*(_[a-z0-9]+)*$');
final _tableSuffix = RegExp(r'^[a-z0-9]+(_[a-z0-9]+)*$');

/// What a feature registers.
final class LibraryFeature {
  /// A feature [id] whose tables are created by [steps].
  const LibraryFeature({
    required this.id,
    required this.steps,
    this.tables = const [],
    this.bookTables = const {},
    this.onBookDeleted,
    this.onTimelineMoved,
    this.onPositionsMapped,
    this.backupSections = const [],
  });

  /// Stable id: lower-case words joined by `_` (for example `playback`).
  /// Never change it once shipped: the feature's version is stored under it.
  final String id;

  /// The feature's own numbered steps. `toVersion` is the feature's schema
  /// version: 1, 2, 3 ... without gaps; several steps may share a version
  /// and run in order in one transaction. Step names are unique within the
  /// feature.
  final List<LibraryMigrationStep> steps;

  /// Every table the steps create. Each is named `<id>_<something>` so
  /// features cannot collide, and none may be a core table.
  final List<String> tables;

  /// Tables that reference a book: table name to the column holding the book
  /// id. Each must be in [tables] and declare
  /// `REFERENCES items (id) ON DELETE CASCADE` on that column.
  final Map<String, String> bookTables;

  /// Optional explicit cleanup for data without a foreign key.
  final BookDeletedHook? onBookDeleted;

  /// Optional: moves the feature's per-position rows (bookmarks) when books
  /// are bound or unbound, so no row is lost with the removed book.
  final TimelineMovedHook? onTimelineMoved;

  /// Optional: moves the feature's per-position rows (bookmarks) of a book
  /// whose timeline changed in place.
  final PositionsMappedHook? onPositionsMapped;

  /// Optional sections added to the backup (ids are checked at registration).
  final List<BackupSection> backupSections;

  /// The version the registered steps reach.
  int get latestVersion =>
      steps.fold(0, (v, s) => s.toVersion > v ? s.toVersion : v);
}

/// A feature whose stored version is newer than the registered steps reach.
final class LibraryFeatureNewer {
  const LibraryFeatureNewer({
    required this.featureId,
    required this.foundVersion,
    required this.supportedVersion,
  });

  /// The feature.
  final String featureId;

  /// Version stored in the database.
  final int foundVersion;

  /// Highest version this build registers.
  final int supportedVersion;

  @override
  String toString() =>
      'LibraryFeatureNewer($featureId, found v$foundVersion, '
      'supported v$supportedVersion)';
}

/// The features registered for a build, validated on registration.
final class LibraryFeatureRegistry {
  /// An empty registry. [reservedTables] defaults to the core tables.
  LibraryFeatureRegistry({this._reservedTables = coreLibraryTableNames});

  final Set<String> _reservedTables;
  final Map<String, LibraryFeature> _features = {};
  final Map<String, String> _tableOwners = {};
  final BackupSectionRegistry _backup = BackupSectionRegistry();
  final Set<String> _disabled = {};

  /// Registers [feature]. Throws [ArgumentError] naming the feature and the
  /// problem for an invalid or duplicate id, steps that skip a version or
  /// repeat a name, a table that is not named `<id>_<name>`, is a core
  /// table or belongs to another feature, a `bookTables` entry that is not
  /// a declared table, or an invalid, reserved or duplicate backup section.
  /// Nothing is registered when it throws.
  void register(LibraryFeature feature) {
    final id = feature.id;
    void fail(String message) =>
        throw ArgumentError.value(id, 'feature', message);

    if (!_featureId.hasMatch(id)) fail('Not a valid feature id');
    if (_features.containsKey(id)) fail('Feature already registered');

    final versions = {for (final s in feature.steps) s.toVersion};
    final latest = feature.latestVersion;
    for (var v = 1; v <= latest; v++) {
      if (!versions.contains(v)) fail('Steps skip version $v');
    }
    final names = <String>{};
    for (final s in feature.steps) {
      if (!names.add(s.name)) fail('Step name ${s.name} is used twice');
    }

    final declared = <String>{};
    for (final table in feature.tables) {
      if (!table.startsWith('${id}_') ||
          !_tableSuffix.hasMatch(table.substring(id.length + 1))) {
        fail('Table $table must be named ${id}_<name> (lower-case)');
      }
      if (_reservedTables.contains(table)) {
        fail('Table $table is a core table');
      }
      final owner = _tableOwners[table];
      if (owner != null) fail('Table $table already belongs to $owner');
      if (!declared.add(table)) fail('Table $table is listed twice');
    }
    if (feature.tables.isNotEmpty && feature.steps.isEmpty) {
      fail('Tables are declared but there are no steps to create them');
    }
    for (final MapEntry(key: table, value: column)
        in feature.bookTables.entries) {
      if (!declared.contains(table)) {
        fail('bookTables lists $table, which is not in tables');
      }
      if (column.isEmpty) fail('bookTables column of $table is empty');
    }

    final scratch = BackupSectionRegistry();
    for (final section in feature.backupSections) {
      try {
        scratch.register(section);
        if (_backup.sections.any((s) => s.id == section.id)) {
          throw ArgumentError.value(
            section.id,
            'id',
            'Backup section already registered by another feature',
          );
        }
      } on ArgumentError catch (e) {
        fail('Backup section ${section.id}: ${e.message}');
      }
    }

    _features[id] = feature;
    for (final table in declared) {
      _tableOwners[table] = id;
    }
    feature.backupSections.forEach(_backup.register);
  }

  /// Registered features in registration order.
  List<LibraryFeature> get features => List.unmodifiable(_features.values);

  /// Whether no feature is registered.
  bool get isEmpty => _features.isEmpty;

  /// Ids of features disabled for this run because the database holds a
  /// newer version of them than this build registers.
  Set<String> get disabledFeatureIds => Set.unmodifiable(_disabled);

  /// Whether [featureId] is registered and not disabled.
  bool isEnabled(String featureId) =>
      _features.containsKey(featureId) && !_disabled.contains(featureId);

  /// Called by the migration runner with the features it found newer in the
  /// database. Replaces the previous set.
  void markNewer(Iterable<LibraryFeatureNewer> newer) {
    _disabled
      ..clear()
      ..addAll(newer.map((n) => n.featureId));
  }

  /// Adds the backup sections of every enabled feature to [target]
  /// (typically `BackupExporter.registry`). Throws when [target] already
  /// holds one of the ids.
  void registerBackupSections(BackupSectionRegistry target) {
    for (final feature in _features.values) {
      if (_disabled.contains(feature.id)) continue;
      feature.backupSections.forEach(target.register);
    }
  }

  /// Runs the delete hooks of the enabled features for [bookId] on [db],
  /// which must be inside the delete transaction.
  Future<void> runBookDeleted(LibraryDatabase db, String bookId) async {
    for (final feature in _features.values) {
      final hook = feature.onBookDeleted;
      if (hook == null || _disabled.contains(feature.id)) continue;
      await hook(db, bookId);
    }
  }

  /// Runs the timeline hooks of the enabled features for [move].
  Future<void> runTimelineMoved(LibraryDatabase db, TimelineMove move) async {
    for (final feature in _features.values) {
      final hook = feature.onTimelineMoved;
      if (hook == null || _disabled.contains(feature.id)) continue;
      await hook(db, move);
    }
  }

  /// Runs every enabled feature's positions hook for [bookId], in
  /// registration order. Called inside the transaction that changes the book.
  Future<void> runPositionsMapped(
    LibraryDatabase db,
    String bookId,
    int Function(int positionMs) map,
  ) async {
    for (final feature in _features.values) {
      final hook = feature.onPositionsMapped;
      if (hook == null || _disabled.contains(feature.id)) continue;
      await hook(db, bookId, map);
    }
  }

  /// Whether any enabled feature has a delete hook.
  bool get hasDeleteHooks => _features.values.any(
    (f) => f.onBookDeleted != null && !_disabled.contains(f.id),
  );
}
