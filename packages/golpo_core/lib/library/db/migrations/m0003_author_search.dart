/// Schema v3: a normalised author column for search (add-library design,
/// "normalised title column for diacritic-insensitive match").
library;

import '../../normalize.dart';
import 'library_migration.dart';

/// Step 2 -> 3: `items` gains `author_normalized` (lower-cased, diacritics
/// removed, like `title_normalized`), filled from every existing author.
///
/// `items` is rebuilt (create, copy, drop, rename, recreate indexes) so its
/// column order and SQL match a new v3 database.
const LibraryMigrationStep m0003AuthorSearch = LibraryMigrationStep(
  toVersion: 3,
  name: 'm0003_author_search',
  apply: _apply,
);

Future<void> _apply(MigrationContext db) async {
  await db.execute(
    'CREATE TABLE "items_new" ("id" TEXT NOT NULL, "kind" TEXT NOT NULL, '
    '"parent_id" TEXT NULL REFERENCES items (id) ON DELETE CASCADE, '
    '"sort_order" INTEGER NOT NULL DEFAULT 0, "title" TEXT NOT NULL, '
    '"title_normalized" TEXT NOT NULL DEFAULT \'\', "author" TEXT NULL, '
    '"cover_path" TEXT NULL, "source_id" TEXT NULL, "source_url" TEXT NULL, '
    '"content_hash" TEXT NULL, "added_at" INTEGER NOT NULL, '
    '"author_normalized" TEXT NOT NULL DEFAULT \'\', PRIMARY KEY ("id"))',
  );
  await db.execute(
    'INSERT INTO items_new (id, kind, parent_id, sort_order, title, '
    'title_normalized, author, cover_path, source_id, source_url, '
    'content_hash, added_at) SELECT id, kind, parent_id, sort_order, title, '
    'title_normalized, author, cover_path, source_id, source_url, '
    'content_hash, added_at FROM items',
  );
  await db.execute('DROP TABLE items');
  await db.execute('ALTER TABLE items_new RENAME TO items');
  await db.execute(
    'CREATE INDEX items_parent_order ON items (parent_id, sort_order)',
  );
  await db.execute(
    'CREATE INDEX items_title_normalized ON items (title_normalized)',
  );
  await db.execute('CREATE INDEX items_content_hash ON items (content_hash)');
  await db.execute('CREATE INDEX items_added_at ON items (added_at)');
  final rows = await db.select(
    "SELECT id, author FROM items WHERE kind = 'book' AND author IS NOT NULL",
  );
  for (final row in rows) {
    final normalized = normalizeTitle(row['author']! as String);
    if (normalized.isEmpty) continue;
    await db.execute('UPDATE items SET author_normalized = ? WHERE id = ?', [
      normalized,
      row['id'],
    ]);
  }
}
