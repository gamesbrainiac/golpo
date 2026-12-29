import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/db/migrations/m0002_linked_files.dart';
import 'package:golpo_core/library/db/migrations/m0003_author_search.dart';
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
    dir = Directory.systemTemp.createTempSync('golpo_m0004_');
    path = '${dir.path}/$dbName';
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('v3 migrates to v7 keeping all data and matching a new v7', () async {
    File(v1FixturePath).copySync(path);
    final v3 = await testRunner(
      migrations: LibraryMigrations(
        targetVersion: 3,
        steps: [m0002LinkedFiles, m0003AuthorSearch],
      ),
    ).prepare(path);
    expect((v3 as LibraryOpened).toVersion, 3);

    final raw = sqlite3.open(path);
    const tables = [
      'items',
      'book_parts',
      'chapters',
      'progress',
      'linked_grants',
      'settings',
    ];
    final before = <String, List<Map<String, Object?>>>{};
    try {
      raw
        ..execute(
          'INSERT INTO linked_grants (uri, kind, taken_at) '
          "VALUES ('content://tree/x', 'tree', 1767225900)",
        )
        ..execute("INSERT INTO settings (key, value) VALUES ('k', 'v')");
      for (final t in tables) {
        before[t] = _rows(raw, t);
        expect(before[t], isNotEmpty, reason: '$t has rows to lose');
      }
      expect(
        raw.select(
          "SELECT name FROM sqlite_master WHERE name = 'acquisition_attempts'",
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
      (3, 10, true),
    );
    expect(userVersionOf(path), 10);

    final db = sqlite3.open(path);
    try {
      for (final t in tables) {
        expect(_rows(db, t), before[t], reason: '$t is unchanged');
      }
      expect(_rows(db, 'acquisition_attempts'), isEmpty);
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

  test(
    'the upgraded table accepts records and rejects a non-sheet kind',
    () async {
      File(v1FixturePath).copySync(path);
      await testRunner(migrations: coreLibraryMigrations()).prepare(path);
      final db = LibraryDatabase(NativeDatabase(File(path)));
      addTearDown(db.close);
      final store = DriftAcquisitionAuditStore(
        db,
        redact: (_, t) => t,
        newId: () => 'a1',
      );
      final a = await store.start(
        pluginId: 'p',
        pluginName: 'P',
        sourceId: 's',
        title: 'T',
        creditCost: 1,
      );
      expect(
        (await store.complete(a.id)).outcome,
        AcquisitionOutcome.completed,
      );
      await expectLater(
        db.customStatement(
          "UPDATE acquisition_attempts SET confirmation_kind = 'one-tap'",
        ),
        throwsA(anything),
      );
    },
  );
}
