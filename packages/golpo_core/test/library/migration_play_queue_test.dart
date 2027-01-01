@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/db/migrations/m0002_linked_files.dart';
import 'package:golpo_core/library/db/migrations/m0003_author_search.dart';
import 'package:golpo_core/library/db/migrations/m0004_acquisition_attempts.dart';
import 'package:golpo_core/library/db/migrations/m0005_companion_texts.dart';
import 'package:golpo_core/library/db/migrations/m0006_recent_searches.dart';
import 'package:golpo_core/library/db/migrations/m0007_downloads.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../fixtures/db/v1_fixture.dart';
import 'migration_runner_test.dart' show schemaOf;
import 'migration_test_support.dart';

List<Map<String, Object?>> _rows(Database db, String table) => [
  for (final r in db.select('SELECT * FROM "$table" ORDER BY rowid')) Map.of(r),
];

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('golpo_m0008_');
    path = '${dir.path}/$dbName';
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('v7 migrates to the current version keeping all data and matching a new one', () async {
    File(v1FixturePath).copySync(path);
    final v7 = await testRunner(
      migrations: LibraryMigrations(
        targetVersion: 7,
        steps: [
          m0002LinkedFiles,
          m0003AuthorSearch,
          m0004AcquisitionAttempts,
          m0005CompanionTexts,
          m0006RecentSearches,
          m0007Downloads,
        ],
      ),
    ).prepare(path);
    expect((v7 as LibraryOpened).toVersion, 7);

    final raw = sqlite3.open(path);
    final tables = [
      for (final r in raw.select(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT "
        "LIKE 'sqlite_%'",
      ))
        r['name'] as String,
    ];
    final before = <String, List<Map<String, Object?>>>{};
    try {
      raw.execute("INSERT INTO settings (key, value) VALUES ('k', 'v')");
      raw.execute(
        'INSERT INTO recent_searches (fold_key, query, last_used) '
        "VALUES ('dracula', 'Dracula', 5)",
      );
      for (final t in tables) {
        before[t] = _rows(raw, t);
      }
      expect(before['items'], isNotEmpty);
      expect(before['recent_searches'], isNotEmpty);
      expect(
        raw.select("SELECT name FROM sqlite_master WHERE name = 'play_queue'"),
        isEmpty,
      );
    } finally {
      raw.close();
    }

    final outcome = await testRunner(migrations: coreLibraryMigrations())
        .prepare(path);
    final opened = outcome as LibraryOpened;
    expect(
      (opened.fromVersion, opened.toVersion, opened.migrated),
      (7, 12, true),
    );
    expect(userVersionOf(path), 12);

    final db = sqlite3.open(path);
    try {
      for (final t in tables) {
        expect(_rows(db, t), before[t], reason: '$t is unchanged');
      }
      expect(_rows(db, 'play_queue'), isEmpty);
      expect(db.select('PRAGMA integrity_check').single.values.single, 'ok');
    } finally {
      db.close();
    }

    final fresh = '${dir.path}/fresh.sqlite';
    final freshDb = LibraryDatabase(NativeDatabase(File(fresh)));
    await freshDb.customSelect('SELECT 1').get();
    await freshDb.close();
    expect(schemaOf(path), schemaOf(fresh));
  });

  test('the migrated table keeps its order and cascades on delete', () async {
    File(v1FixturePath).copySync(path);
    await testRunner(migrations: coreLibraryMigrations()).prepare(path);
    final db = LibraryDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);
    const a = '1f1f1f1f-0000-4000-8000-00000000000a';
    const b = '1f1f1f1f-0000-4000-8000-00000000000b';
    final store = DriftPlayQueueStore(db);
    await store.save([b, a]);
    expect(await store.load(), [b, a]);
    await db.customStatement('DELETE FROM items WHERE id = ?', [b]);
    expect(await store.load(), [a]);
    // Deleting the folder removes the book inside it, and its queue entry.
    await db.customStatement(
      "DELETE FROM items WHERE id = '1f1f1f1f-0000-4000-8000-000000000001'",
    );
    expect(await store.load(), isEmpty);
  });

  test('a database of a newer version is refused, not changed', () async {
    File(v1FixturePath).copySync(path);
    await testRunner(migrations: coreLibraryMigrations()).prepare(path);
    final raw = sqlite3.open(path);
    raw.execute('PRAGMA user_version = 13');
    raw.close();
    final outcome = await testRunner(migrations: coreLibraryMigrations())
        .prepare(path);
    expect(outcome, isA<LibraryNewerSchema>());
    expect(userVersionOf(path), 13);
  });
}
