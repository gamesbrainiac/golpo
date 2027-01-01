// m0010 (complete-book-details task 2.2): the table of book details is added
// to a version 9 database whose every row stays.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../fixtures/db/v1_fixture.dart';
import '../fixtures/db/v9_fixture.dart';
import 'migration_runner_test.dart' show schemaOf;
import 'migration_test_support.dart';

const _table = 'book_details';

List<Map<String, Object?>> _rows(Database db, String table) => [
  for (final r in db.select('SELECT * FROM "$table" ORDER BY rowid')) Map.of(r),
];

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('golpo_m0010_');
    path = '${dir.path}/$dbName';
    File(v9FixturePath).copySync(path);
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<LibraryOpened> migrate() async =>
      await testRunner(migrations: coreLibraryMigrations()).prepare(path)
          as LibraryOpened;

  test('a version 9 database with data keeps every row and matches a new '
      'version 12', () async {
    expect(userVersionOf(path), 9);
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
    expect(before, hasLength(16));
    expect(before.keys, isNot(contains(_table)));

    final opened = await migrate();

    expect(
      (opened.fromVersion, opened.toVersion, opened.migrated),
      (9, 12, true),
    );
    expect(userVersionOf(path), 12);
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

  test('authors and covers that were there have an unknown source and nothing '
      'replaces or removes them', () async {
    await migrate();
    final db = LibraryDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);
    final repo = DriftLibraryRepository(db);
    const plugin = DetailSource.plugin('org.example.meta');

    for (final source in const [plugin, DetailSource.file()]) {
      await repo.fillMissingDetails(
        v1BookA,
        author: 'Another',
        coverPath: 'Covers/other.jpg',
        source: source,
      );
    }
    expect(await repo.removePluginDetails('org.example.meta'), isEmpty);

    final a = (await repo.getMetadata(v1BookA))!;
    expect((a.author.value, a.author.source), ('Bibhutibhushan', null));
    expect((a.cover.value, a.cover.source), (v9CoverPath, null));

    // The cover the user removed before the update stays removed.
    final filled = await repo.fillMissingDetails(
      v9BookC,
      author: 'Someone',
      coverPath: 'Covers/c.jpg',
      source: plugin,
    );
    expect(filled, {MissingDetail.author});
    final c = (await repo.getMetadata(v9BookC))!;
    expect(c.cover.isCleared, isTrue);
    expect((c.author.value, c.author.source), ('Someone', plugin));
  });

  test('the table refuses an unknown origin, a plugin without id, an empty '
      'value of a plugin and a missing book', () async {
    await migrate();
    final db = sqlite3.open(path)..execute('PRAGMA foreign_keys = ON');
    addTearDown(db.close);
    void insert(String values) =>
        db.execute('INSERT INTO $_table VALUES ($values)');
    insert("'$v1BookA', 'isbn', NULL, 'user', NULL");
    insert("'$v1BookA', 'publisher', 'P', 'plugin', 'p'");
    for (final bad in [
      "'$v1BookA', 'isbn', '1', 'file', NULL", // a second row of one field
      "'$v1BookA', 'language', 'en', 'guess', NULL",
      "'$v1BookA', 'language', 'en', 'plugin', NULL",
      "'$v1BookA', 'language', 'en', 'file', 'p'",
      "'$v1BookA', 'language', NULL, 'plugin', 'p'",
      "'nobody', 'language', 'en', 'file', NULL",
    ]) {
      expect(() => insert(bad), throwsA(isA<SqliteException>()), reason: bad);
    }
  });

  test('a database of a newer version is refused, not changed', () async {
    await migrate();
    sqlite3.open(path)
      ..execute('PRAGMA user_version = 13')
      ..close();
    final outcome = await testRunner(migrations: coreLibraryMigrations())
        .prepare(path);
    expect(outcome, isA<LibraryNewerSchema>());
    expect(userVersionOf(path), 13);
  });
}
