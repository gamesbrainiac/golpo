import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/db/migrations/m0002_linked_files.dart';
import 'package:golpo_core/library/db/migrations/m0003_author_search.dart';
import 'package:golpo_core/library/db/migrations/m0004_acquisition_attempts.dart';
import 'package:golpo_core/library/db/migrations/m0005_companion_texts.dart';
import 'package:golpo_core/library/db/migrations/m0006_recent_searches.dart';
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
    dir = Directory.systemTemp.createTempSync('golpo_m0007_');
    path = '${dir.path}/$dbName';
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('v6 migrates to v7 keeping all data and matching a new v7', () async {
    File(v1FixturePath).copySync(path);
    final v6 = await testRunner(
      migrations: LibraryMigrations(
        targetVersion: 6,
        steps: [
          m0002LinkedFiles,
          m0003AuthorSearch,
          m0004AcquisitionAttempts,
          m0005CompanionTexts,
          m0006RecentSearches,
        ],
      ),
    ).prepare(path);
    expect((v6 as LibraryOpened).toVersion, 6);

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
      raw.execute(
        'INSERT INTO acquisition_attempts (id, plugin_id, plugin_name, '
        'source_id, title, method, credit_cost, outcome, started_at) VALUES '
        "('a1', 'p', 'P', 's', 'T', 'credit', 1, 'pending', 9)",
      );
      for (final t in tables) {
        before[t] = _rows(raw, t);
      }
      expect(before['items'], isNotEmpty);
      expect(before['recent_searches'], isNotEmpty);
      expect(
        raw.select(
          "SELECT name FROM sqlite_master WHERE name LIKE 'download%'",
        ),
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
      (6, 11, true),
    );
    expect(userVersionOf(path), 11);

    final db = sqlite3.open(path);
    try {
      for (final t in tables) {
        expect(_rows(db, t), before[t], reason: '$t is unchanged');
      }
      expect(_rows(db, 'downloads'), isEmpty);
      expect(_rows(db, 'download_files'), isEmpty);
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

  test('the tables hold no URL, header, key or token column', () async {
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    Future<List<String>> columns(String table) async => [
      for (final r
          in await db.customSelect('PRAGMA table_info("$table")').get())
        r.read<String>('name'),
    ];
    expect(await columns('downloads'), [
      'id',
      'kind',
      'book_id',
      'target_book_id',
      'plugin_id',
      'item_id',
      'title',
      'author',
      'state',
      'state_reason',
      'attention_fix',
      'queue_order',
      'cellular_once',
      'encryption_scheme',
      'metadata_json',
      'enqueued_at',
      'updated_at',
      'finished_at',
    ]);
    expect(await columns('download_files'), [
      'entry_id',
      'ordinal',
      'state',
      'size_bytes',
      'sha256',
      'mime_type',
      'bytes_done',
      'etag',
      'last_modified',
      'attempts',
      'error_code',
      'updated_at',
    ]);
  });
}
