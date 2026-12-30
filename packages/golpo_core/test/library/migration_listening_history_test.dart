// m0011 (add-book-summaries task 3.2): the tables of played audio, of the
// answer about earlier listening and of summaries are added to a version 10
// database whose every row stays.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../fixtures/db/v10_fixture.dart';
import '../fixtures/db/v1_fixture.dart';
import 'migration_runner_test.dart' show schemaOf;
import 'migration_test_support.dart';

const _tables = ['played_stretches', 'heard_before_answers', 'book_summaries'];

List<Map<String, Object?>> _rows(Database db, String table) => [
  for (final r in db.select('SELECT * FROM "$table" ORDER BY rowid')) Map.of(r),
];

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('golpo_m0011_');
    path = '${dir.path}/$dbName';
    File(v10FixturePath).copySync(path);
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<LibraryOpened> migrate() async =>
      await testRunner(migrations: coreLibraryMigrations()).prepare(path)
          as LibraryOpened;

  test('a version 10 database with data keeps every row and matches a new '
      'version 11', () async {
    expect(userVersionOf(path), 10);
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
    expect(before, hasLength(17));
    expect(before.keys.toSet().intersection(_tables.toSet()), isEmpty);

    final opened = await migrate();

    expect(
      (opened.fromVersion, opened.toVersion, opened.migrated),
      (10, 11, true),
    );
    expect(userVersionOf(path), 11);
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

  test('a position from before is asked about and counts for nothing until '
      'then', () async {
    await migrate();
    final db = LibraryDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);
    final progress = DriftProgressStore(db);
    expect(await progress.playedSpans(v1BookA), isEmpty);
    final question = await HeardBefore(
      progress: progress,
      audio: AudioChapterSource(
        LibraryAudioChapterLibrary(DriftLibraryRepository(db)),
      ),
    ).questionFor(v1BookA);
    expect(question!.upToMs, 754321);
  });

  test('the tables refuse what is impossible and go with the book', () async {
    await migrate();
    final db = sqlite3.open(path)..execute('PRAGMA foreign_keys = ON');
    addTearDown(db.close);
    void insert(String table, String values) =>
        db.execute('INSERT INTO $table VALUES ($values)');
    String summary(String book, String kind, [int block = 3]) =>
        "'$book', '$kind', '', NULL, 0, 0, $block, 'm', 'f', 'b', 1";
    insert('played_stretches', "'$v1BookA', 0, 5");
    insert('heard_before_answers', "'$v1BookA', 1");
    insert('book_summaries', summary(v1BookA, 'storySoFar'));
    for (final (table, values) in [
      ('played_stretches', "'$v1BookA', 0, 9"),
      ('played_stretches', "'$v1BookA', 5, 5"),
      ('played_stretches', "'$v1BookA', -1, 5"),
      ('played_stretches', "'nobody', 0, 5"),
      ('heard_before_answers', "'$v1BookA', 0"),
      ('heard_before_answers', "'$v1BookB', 2"),
      ('book_summaries', summary(v1BookA, 'storySoFar')),
      ('book_summaries', summary(v1BookA, 'moral')),
      ('book_summaries', summary(v1BookA, 'place', -1)),
      ('book_summaries', summary('nobody', 'place')),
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
      ..execute('PRAGMA user_version = 12')
      ..close();
    final outcome = await testRunner(migrations: coreLibraryMigrations())
        .prepare(path);
    expect(outcome, isA<LibraryNewerSchema>());
    expect(userVersionOf(path), 12);
  });
}
