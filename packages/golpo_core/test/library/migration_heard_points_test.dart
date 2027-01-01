// m0009 (locate-by-listening task 5.1): the table of places found by
// listening is added to a version 8 database whose every row stays.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../fixtures/db/v1_fixture.dart';
import '../fixtures/db/v8_fixture.dart';
import 'migration_runner_test.dart' show schemaOf;
import 'migration_test_support.dart';

const _table = 'text_heard_points';

List<Map<String, Object?>> _rows(Database db, String table) => [
  for (final r in db.select('SELECT * FROM "$table" ORDER BY rowid')) Map.of(r),
];

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('golpo_m0009_');
    path = '${dir.path}/$dbName';
    File(v8FixturePath).copySync(path);
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<LibraryOpened> migrate() async =>
      await testRunner(migrations: coreLibraryMigrations()).prepare(path)
          as LibraryOpened;

  test('a version 8 database with data keeps every row and matches a new '
      'version 13', () async {
    expect(userVersionOf(path), 8);
    final raw = sqlite3.open(path);
    final before = <String, List<Map<String, Object?>>>{};
    try {
      for (final r in raw.select(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT "
        "LIKE 'sqlite_%'",
      )) {
        final name = r['name'] as String;
        before[name] = _rows(raw, name);
        expect(before[name], isNotEmpty, reason: '$name has rows to lose');
      }
    } finally {
      raw.close();
    }
    expect(before, hasLength(15));
    expect(before.keys, isNot(contains(_table)));

    final opened = await migrate();

    expect(
      (opened.fromVersion, opened.toVersion, opened.migrated),
      (8, 13, true),
    );
    expect(userVersionOf(path), 13);
    final db = sqlite3.open(path);
    try {
      for (final MapEntry(key: name, value: rows) in before.entries) {
        expect(_rows(db, name), rows, reason: '$name is unchanged');
      }
      expect(_rows(db, _table), isEmpty);
      expect(db.select('PRAGMA integrity_check').single.values.single, 'ok');
      expect(db.select('PRAGMA foreign_key_check'), isEmpty);
    } finally {
      db.close();
    }

    final fresh = '${dir.path}/fresh.sqlite';
    final freshDb = LibraryDatabase(NativeDatabase(File(fresh)));
    await freshDb.customSelect('SELECT 1').get();
    await freshDb.close();
    expect(schemaOf(path), schemaOf(fresh));
  });

  test('the migrated library estimates as before, takes a heard point, and '
      'deleting the book removes it', () async {
    await migrate();
    final db = LibraryDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);
    final own = await CorrectionPointStore(db).pointsFor(v1BookA, 0);
    expect(
      [for (final p in own) (p.audioMs, p.textBlock, p.wordOffset)],
      [(60000, 1, 101), (120000, 4, 444)],
    );
    await db.customStatement(
      'INSERT INTO $_table (book_id, audio_chapter_id, audio_ms, text_block, '
      "word_offset, created_at) VALUES ('$v1BookA', '0', 180000, 5, 600, 1)",
    );
    expect(await HeardPointStore(db).pointsFor(v1BookA, 0), hasLength(1));

    await db.customStatement('DELETE FROM items WHERE id = ?', [v1BookA]);

    expect(await db.select(db.textHeardPoints).get(), isEmpty);
  });

  test('the table refuses negative values, a second row for one moment and a '
      'missing book', () async {
    await migrate();
    final db = sqlite3.open(path)..execute('PRAGMA foreign_keys = ON');
    addTearDown(db.close);
    void insert(String book, int ms, int block, int word) => db.execute(
      "INSERT INTO $_table VALUES ('$book', '0', $ms, $block, $word, 1)",
    );
    insert(v1BookA, 5, 1, 1);
    expect(() => insert(v1BookA, 5, 2, 2), throwsA(isA<SqliteException>()));
    expect(() => insert(v1BookA, -1, 1, 1), throwsA(isA<SqliteException>()));
    expect(() => insert(v1BookA, 6, -1, 1), throwsA(isA<SqliteException>()));
    expect(() => insert(v1BookA, 6, 1, -1), throwsA(isA<SqliteException>()));
    expect(() => insert('nobody', 6, 1, 1), throwsA(isA<SqliteException>()));
  });

  test('a database of a newer version is refused, not changed', () async {
    await migrate();
    sqlite3.open(path)
      ..execute('PRAGMA user_version = 14')
      ..close();
    final outcome = await testRunner(migrations: coreLibraryMigrations())
        .prepare(path);
    expect(outcome, isA<LibraryNewerSchema>());
    expect(userVersionOf(path), 14);
  });
}
