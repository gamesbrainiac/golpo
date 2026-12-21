import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/db/migrations/m0002_linked_files.dart';
import 'package:golpo_core/library/db/migrations/m0003_author_search.dart';
import 'package:golpo_core/library/db/migrations/m0004_acquisition_attempts.dart';
import 'package:golpo_core/library/db/migrations/m0005_companion_texts.dart';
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
    dir = Directory.systemTemp.createTempSync('golpo_m0006_');
    path = '${dir.path}/$dbName';
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test(
    'v5 migrates to the current schema keeping all data and matching a new one',
    () async {
      File(v1FixturePath).copySync(path);
      final v5 = await testRunner(
        migrations: LibraryMigrations(
          targetVersion: 5,
          steps: [
            m0002LinkedFiles,
            m0003AuthorSearch,
            m0004AcquisitionAttempts,
            m0005CompanionTexts,
          ],
        ),
      ).prepare(path);
      expect((v5 as LibraryOpened).toVersion, 5);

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
        for (final t in tables) {
          before[t] = _rows(raw, t);
        }
        expect(before['items'], isNotEmpty);
        expect(
          raw.select(
            "SELECT name FROM sqlite_master WHERE name = 'recent_searches'",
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
        (5, LibraryDatabase.currentSchemaVersion, true),
      );
      expect(userVersionOf(path), LibraryDatabase.currentSchemaVersion);

      final db = sqlite3.open(path);
      try {
        for (final t in tables) {
          expect(_rows(db, t), before[t], reason: '$t is unchanged');
        }
        expect(_rows(db, 'recent_searches'), isEmpty);
        expect(db.select('PRAGMA integrity_check').single.values.single, 'ok');
      } finally {
        db.close();
      }

      final fresh = '${dir.path}/fresh.sqlite';
      final freshDb = LibraryDatabase(NativeDatabase(File(fresh)));
      await freshDb.customSelect('SELECT 1').get();
      await freshDb.close();
      expect(schemaOf(path), schemaOf(fresh));
    },
  );

  test('the table holds exactly the query, its key and its time', () async {
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final columns = [
      for (final r
          in await db
              .customSelect('PRAGMA table_info("recent_searches")')
              .get())
        r.read<String>('name'),
    ];
    expect(columns, ['fold_key', 'query', 'last_used']);
  });
}
