/// Schema v6: recent searches (add-search-and-downloads design D4).
library;

import 'library_migration.dart';

/// Step 5 -> 6: creates `recent_searches` (the query text, its dedupe key and
/// when it was last run) and its index. Nothing existing is touched. The
/// table has no foreign key and holds no plugin id, result or count.
const LibraryMigrationStep m0006RecentSearches = LibraryMigrationStep(
  toVersion: 6,
  name: 'm0006_recent_searches',
  apply: _apply,
);

Future<void> _apply(MigrationContext db) async {
  await db.execute(
    'CREATE TABLE "recent_searches" ("fold_key" TEXT NOT NULL, "query" TEXT '
    'NOT NULL, "last_used" INTEGER NOT NULL, PRIMARY KEY ("fold_key"))',
  );
  await db.execute(
    'CREATE INDEX recent_searches_last_used ON recent_searches (last_used)',
  );
}
