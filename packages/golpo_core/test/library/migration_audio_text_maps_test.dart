// m0013 (follow-the-audio task 2.1): the tables of the maps between audio and
// text are added to a version 12 database whose every row stays.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../fixtures/db/v12_fixture.dart';
import '../fixtures/db/v1_fixture.dart';
import 'migration_runner_test.dart' show schemaOf;
import 'migration_test_support.dart';

const _tables = ['audio_text_map_books', 'audio_text_maps', 'heard_pieces'];

List<Map<String, Object?>> _rows(Database db, String table) => [
  for (final r in db.select('SELECT * FROM "$table" ORDER BY rowid')) Map.of(r),
];

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('golpo_m0013_');
    path = '${dir.path}/$dbName';
    File(v12FixturePath).copySync(path);
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<LibraryOpened> migrate() async =>
      await testRunner(migrations: coreLibraryMigrations()).prepare(path)
          as LibraryOpened;

  test('a version 12 database with data keeps every row and matches a new '
      'version 13', () async {
    expect(userVersionOf(path), 12);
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
    expect(before, hasLength(22));
    expect(before.keys.toSet().intersection(_tables.toSet()), isEmpty);

    final opened = await migrate();

    expect(
      (opened.fromVersion, opened.toVersion, opened.migrated),
      (12, 13, true),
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

  test('the tables refuse what is impossible and go with the book, the text '
      'and the audio file', () async {
    await migrate();
    final db = sqlite3.open(path)..execute('PRAGMA foreign_keys = ON');
    addTearDown(db.close);
    final part =
        db
                .select(
                  "SELECT id FROM book_parts WHERE book_id = '$v1BookA' LIMIT 1",
                )
                .single['id']
            as String;
    db
      ..execute('UPDATE companion_texts SET book_id = NULL')
      ..execute(
        'INSERT INTO companion_texts (id, book_id, format, title, '
        'source_kind, size, sha256, converted_version, imported_at) VALUES '
        "('map-text', '$v1BookA', 'epub', 'T', 'device', 1, 's', 1, 1)",
      );
    void insert(String table, String values) =>
        db.execute('INSERT INTO $table VALUES ($values)');
    String book(String id, [String text = 'map-text', String why = 'NULL']) =>
        "'$id', '$text', 'p', 0, $why, NULL";
    String file(
      String id, {
      String book = v1BookA,
      int done = 0,
      int starts = 0,
      String version = 'NULL',
      String body = 'NULL',
    }) => "'$id', '$book', 'p', $done, $starts, 0, $version, $body";
    void fill() {
      insert('audio_text_map_books', book(v1BookA));
      insert('audio_text_maps', file(part));
      insert('heard_pieces', "'$part', 0, 5, x'00'");
    }

    fill();
    for (final (table, values) in [
      ('audio_text_map_books', book(v1BookA)),
      ('audio_text_map_books', book('nobody')),
      ('audio_text_maps', file(part)),
      ('audio_text_maps', file('nothing')),
      ('heard_pieces', "'$part', 0, 9, x'00'"),
      ('heard_pieces', "'$part', -1, 9, x'00'"),
      ('heard_pieces', "'$part', 9, 9, x'00'"),
      ('heard_pieces', "'nothing', 9, 10, x'00'"),
    ]) {
      expect(
        () => insert(table, values),
        throwsA(isA<SqliteException>()),
        reason: '$table $values',
      );
    }
    db.execute('DELETE FROM audio_text_maps');
    for (final values in [
      file(part, book: 'nobody'),
      file(part, done: 1),
      file(part, starts: -1),
      file(part, version: '1'),
      file(part, body: "x'00'"),
    ]) {
      expect(
        () => insert('audio_text_maps', values),
        throwsA(isA<SqliteException>()),
        reason: values,
      );
    }
    db.execute('DELETE FROM audio_text_map_books');
    for (final values in [
      book(v1BookA, 'no text'),
      book(v1BookA, 'map-text', "'otherText'"),
    ]) {
      expect(
        () => insert('audio_text_map_books', values),
        throwsA(isA<SqliteException>()),
        reason: values,
      );
    }

    fill();
    db.execute("UPDATE companion_texts SET id = 'again' WHERE id = 'map-text'");
    expect(_rows(db, 'audio_text_map_books').single['text_id'], 'again');
    db.execute("DELETE FROM book_parts WHERE id = '$part'");
    expect([for (final t in _tables) _rows(db, t).length], [1, 0, 0]);
    db.execute("DELETE FROM companion_texts WHERE id = 'again'");
    expect(_rows(db, 'audio_text_map_books'), isEmpty);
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
