import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/db/migrations/m0002_linked_files.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../fixtures/db/v1_fixture.dart';
import 'migration_test_support.dart';

/// Every table with a foreign key to `items (id)` in a v2 library: `items`
/// itself (`parent_id`), the core `book_parts`, `chapters` and `progress`,
/// and the playback feature's `playback_bookmarks`. (`linked_grants` and
/// `settings` have no key to items but are kept too, as is
/// `playback_settings`.)
const _childTables = [
  'book_parts',
  'chapters',
  'progress',
  'playback_bookmarks',
  'linked_grants',
  'settings',
  'playback_settings',
];

// Decomposed: "e" followed by U+0301.
const _decomposedAuthor = 'Renée Zellweger';
const _banglaAuthor = 'বিভূতিভূষণ';

List<Map<String, Object?>> _rows(Database db, String table) => [
  for (final r in db.select('SELECT * FROM "$table" ORDER BY rowid')) Map.of(r),
];

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('golpo_m0003_');
    path = '${dir.path}/$dbName';
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  LibraryFeatureRegistry features() =>
      LibraryFeatureRegistry()..register(playbackLibraryFeature());

  test(
    'rebuilding items keeps every child row; authors are backfilled',
    () async {
      // A v2 database with the playback feature, made by the real steps.
      File(v1FixturePath).copySync(path);
      final v2 = await testRunner(
        migrations: LibraryMigrations(
          targetVersion: 2,
          steps: [m0002LinkedFiles],
        ),
        features: features(),
      ).prepare(path);
      expect((v2 as LibraryOpened).toVersion, 2);

      final raw = sqlite3.open(path);
      try {
        raw.execute('PRAGMA foreign_keys = ON');
        void item(
          String id,
          String kind,
          String title,
          String? parent,
          String? author,
        ) {
          raw.execute(
            'INSERT INTO items (id, kind, parent_id, title, title_normalized, '
            'author, added_at) VALUES (?, ?, ?, ?, ?, ?, 1767225600)',
            [id, kind, parent, title, title.toLowerCase(), author],
          );
        }

        item('f1', 'folder', 'Sci-fi', null, null);
        item('f2', 'folder', 'Classics', 'f1', null);
        item('b-bn', 'book', 'পথের পাঁচালী', 'f2', _banglaAuthor);
        item('b-dec', 'book', 'Zoë', 'f1', _decomposedAuthor);
        item('b-null', 'book', 'Dune', 'f2', null);
        for (final id in ['b-bn', 'b-dec', 'b-null']) {
          raw
            ..execute(
              'INSERT INTO book_parts (id, book_id, part_index, relative_path, '
              'duration_ms, size_bytes, document_uri, grant_uri, display_name, '
              'modified_at_ms) VALUES (?, ?, 0, ?, 5000, 99, ?, ?, ?, 12345)',
              [
                'p-$id',
                id,
                'a.m4b',
                'content://docs/$id',
                'content://tree/$id',
                'a.m4b',
              ],
            )
            ..execute(
              'INSERT INTO chapters (id, book_id, chapter_index, title, '
              'start_ms, end_ms) VALUES (?, ?, 0, ?, 0, 5000)',
              ['c-$id', id, 'অধ্যায় $id'],
            )
            ..execute(
              'INSERT INTO progress (book_id, position_ms, finished, speed, '
              'last_played_at) VALUES (?, 4321, 0, 1.5, 1767225700)',
              [id],
            )
            ..execute(
              'INSERT INTO playback_bookmarks (book_id, position_ms, '
              "created_at, note, kind) VALUES (?, 777, 1767225800, 'নোট', "
              "'manual')",
              [id],
            )
            ..execute(
              'INSERT INTO linked_grants (uri, kind, taken_at) '
              "VALUES (?, 'tree', 1767225900)",
              ['content://tree/$id'],
            );
        }
        raw
          ..execute("INSERT INTO settings (key, value) VALUES ('k', 'v')")
          ..execute(
            "INSERT INTO playback_settings (key, value) VALUES ('s', 't')",
          );
      } finally {
        raw.close();
      }

      final before = sqlite3.open(path);
      final children = <String, List<Map<String, Object?>>>{};
      late List<Map<String, Object?>> itemsBefore;
      try {
        for (final t in _childTables) {
          children[t] = _rows(before, t);
          expect(children[t], isNotEmpty, reason: '$t has rows to lose');
        }
        itemsBefore = _rows(before, 'items');
      } finally {
        before.close();
      }

      final outcome = await testRunner(
        migrations: coreLibraryMigrations(),
        features: features(),
      ).prepare(path);
      final opened = outcome as LibraryOpened;
      expect((opened.fromVersion, opened.toVersion), (2, 13));

      final db = sqlite3.open(path);
      try {
        for (final t in _childTables) {
          expect(_rows(db, t), children[t], reason: '$t is unchanged');
        }
        // Items keep every old column; the new one is added.
        final after = _rows(db, 'items');
        expect(after, hasLength(itemsBefore.length));
        for (var i = 0; i < after.length; i++) {
          final row = Map.of(after[i]);
          final normalized = row.remove('author_normalized');
          expect(row, itemsBefore[i]);
          final author = row['author'] as String?;
          expect(normalized, switch (author) {
            _banglaAuthor => _banglaAuthor,
            _decomposedAuthor => 'renee zellweger',
            _ => author == null ? '' : normalizeTitle(author),
          }, reason: 'author_normalized of ${row['id']}');
        }
        expect(db.select('PRAGMA foreign_key_check'), isEmpty);
        expect(db.select('PRAGMA integrity_check').single.values.single, 'ok');
        final indexes = {
          for (final r in db.select("PRAGMA index_list('items')"))
            r['name'] as String,
        };
        expect(
          indexes,
          containsAll([
            'items_parent_order',
            'items_title_normalized',
            'items_content_hash',
            'items_added_at',
          ]),
        );
        // The cascade still works on the rebuilt table.
        db.execute('PRAGMA foreign_keys = ON');
        db.execute("DELETE FROM items WHERE id = 'f2'");
        expect(
          db.select("SELECT * FROM progress WHERE book_id = 'b-bn'"),
          isEmpty,
        );
        expect(
          db.select(
            "SELECT * FROM playback_bookmarks WHERE book_id = 'b-null'",
          ),
          isEmpty,
        );
        expect(
          db.select("SELECT * FROM progress WHERE book_id = 'b-dec'"),
          hasLength(1),
        );
      } finally {
        db.close();
      }
    },
  );
}
