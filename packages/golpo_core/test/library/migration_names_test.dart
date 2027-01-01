// m0012 (add-book-summaries task 7.2): the tables of the people and places are
// added to a version 11 database whose every row stays, summaries included.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../fixtures/db/v11_fixture.dart';
import '../fixtures/db/v1_fixture.dart';
import 'migration_runner_test.dart' show schemaOf;
import 'migration_test_support.dart';

const _tables = ['chapter_names', 'joined_names'];

List<Map<String, Object?>> _rows(Database db, String table) => [
  for (final r in db.select('SELECT * FROM "$table" ORDER BY rowid')) Map.of(r),
];

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('golpo_m0012_');
    path = '${dir.path}/$dbName';
    File(v11FixturePath).copySync(path);
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<LibraryOpened> migrate() async =>
      await testRunner(migrations: coreLibraryMigrations()).prepare(path)
          as LibraryOpened;

  test('a version 11 database with data keeps every row and matches a new '
      'version 13', () async {
    expect(userVersionOf(path), 11);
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
    expect(before, hasLength(20));
    expect(before.keys.toSet().intersection(_tables.toSet()), isEmpty);

    final opened = await migrate();

    expect(
      (opened.fromVersion, opened.toVersion, opened.migrated),
      (11, 13, true),
    );
    expect(userVersionOf(path), 13);
    final db = sqlite3.open(path);
    try {
      for (final MapEntry(key: name, value: rows) in before.entries) {
        expect(_rows(db, name), rows, reason: '$name is unchanged');
      }
      for (final t in _tables) {
        expect(_rows(db, t), isEmpty);
      }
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

  test('a summary from before is still there to be read', () async {
    await migrate();
    final db = LibraryDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);
    final store = SummaryStore(db);
    expect(
      (await store.read(v1BookA, SummarySubject.character('mina')))!.text,
      'A person.',
    );
    expect(await store.chapterNames(v1BookA), isEmpty);
    expect(await store.joinedNames(v1BookA), isNull);
  });

  test('the tables refuse what is impossible and go with the book', () async {
    await migrate();
    final db = sqlite3.open(path)..execute('PRAGMA foreign_keys = ON');
    addTearDown(db.close);
    void insert(String table, String values) =>
        db.execute('INSERT INTO $table VALUES ($values)');
    String chapter(String book, [int text = 0, int audio = 0, int block = 3]) =>
        "'$book', $text, $audio, $block, 'm', 'f', '[]', 1";
    String joined(String book) => "'$book', 'm', 'f', '{}', 1";
    insert('chapter_names', chapter(v1BookA));
    insert('joined_names', joined(v1BookA));
    for (final (table, values) in [
      ('chapter_names', chapter(v1BookA)),
      ('chapter_names', chapter(v1BookA, -1)),
      ('chapter_names', chapter(v1BookA, 1, -1)),
      ('chapter_names', chapter(v1BookA, 1, 1, -1)),
      ('chapter_names', chapter('nobody')),
      ('joined_names', joined(v1BookA)),
      ('joined_names', joined('nobody')),
    ]) {
      expect(
        () => insert(table, values),
        throwsA(isA<SqliteException>()),
        reason: '$table $values',
      );
    }
    db.execute("DELETE FROM items WHERE id = '$v1BookA'");
    for (final t in _tables) {
      expect(_rows(db, t), isEmpty);
    }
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
