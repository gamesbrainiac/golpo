import 'package:drift/drift.dart';

import 'tables.dart';

part 'library_database.g.dart';

/// The library database, schema version 7.
///
/// The core package only defines the schema; the caller supplies the
/// [QueryExecutor] (a file on device, in memory in tests).
@DriftDatabase(
  tables: [
    Items,
    BookParts,
    LinkedGrants,
    Chapters,
    Progress,
    Settings,
    AcquisitionAttempts,
    CompanionTexts,
    TextChapterMatches,
    TextReadingPositions,
    TextCorrectionPoints,
    RecentSearches,
    Downloads,
    DownloadFiles,
  ],
)
class LibraryDatabase extends _$LibraryDatabase {
  /// Creates the database on [executor].
  LibraryDatabase(super.executor);

  /// Current schema version.
  static const int currentSchemaVersion = 7;

  @override
  int get schemaVersion => currentSchemaVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
