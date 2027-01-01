import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/db/migrations/m0002_linked_files.dart';
import 'package:golpo_core/library/db/migrations/m0003_author_search.dart';
import 'package:golpo_core/library/db/migrations/m0004_acquisition_attempts.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../fixtures/db/v1_fixture.dart';
import '../library/migration_runner_test.dart' show schemaOf;
import '../library/migration_test_support.dart';

const _tables = [
  'companion_texts',
  'text_chapter_matches',
  'text_reading_positions',
  'text_correction_points',
];

List<Map<String, Object?>> _rows(Database db, String table) => [
  for (final r in db.select('SELECT * FROM "$table" ORDER BY rowid')) Map.of(r),
];

void _insertText(Database db, String id, String? bookId) => db.execute(
  'INSERT INTO companion_texts (id, book_id, format, title, authors, '
  'language, source_kind, size, sha256, converted_version, imported_at) '
  "VALUES ('$id', ${bookId == null ? 'NULL' : "'$bookId'"}, 'epub', 'T', "
  "'A', 'en', 'device', 10, 'abc', 1, 1767225600)",
);

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('golpo_txt102_');
    path = '${dir.path}/$dbName';
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Database openRaw() => sqlite3.open(path)..execute('PRAGMA foreign_keys = ON');

  Future<Database> freshV5() async {
    File(v1FixturePath).copySync(path);
    await testRunner(migrations: coreLibraryMigrations()).prepare(path);
    final db = openRaw();
    for (final id in ['book-a', 'book-b']) {
      db.execute(
        'INSERT INTO items (id, kind, title, added_at) '
        "VALUES ('$id', 'book', '$id', 1767225600)",
      );
    }
    return db;
  }

  test('v4 migrates to v5 keeping all data and matching a new v5', () async {
    File(v1FixturePath).copySync(path);
    final v4 = await testRunner(
      migrations: LibraryMigrations(
        targetVersion: 4,
        steps: [m0002LinkedFiles, m0003AuthorSearch, m0004AcquisitionAttempts],
      ),
    ).prepare(path);
    expect((v4 as LibraryOpened).toVersion, 4);

    final raw = sqlite3.open(path);
    const old = ['items', 'book_parts', 'chapters', 'progress', 'settings'];
    final before = <String, List<Map<String, Object?>>>{};
    try {
      raw.execute("INSERT INTO settings (key, value) VALUES ('k', 'v')");
      for (final t in old) {
        before[t] = _rows(raw, t);
        expect(before[t], isNotEmpty, reason: '$t has rows to lose');
      }
      for (final t in _tables) {
        expect(
          raw.select("SELECT name FROM sqlite_master WHERE name = '$t'"),
          isEmpty,
        );
      }
    } finally {
      raw.close();
    }

    final outcome = await testRunner(migrations: coreLibraryMigrations())
        .prepare(path);
    final opened = outcome as LibraryOpened;
    expect(
      (opened.fromVersion, opened.toVersion, opened.migrated),
      (4, 13, true),
    );
    expect(userVersionOf(path), 13);

    final db = sqlite3.open(path);
    try {
      for (final t in old) {
        expect(_rows(db, t), before[t], reason: '$t is unchanged');
      }
      for (final t in _tables) {
        expect(_rows(db, t), isEmpty);
      }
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

  test('a database from a newer build is refused, not downgraded', () async {
    await freshV5().then((d) => d.close());
    final raw = sqlite3.open(path)..execute('PRAGMA user_version = 14');
    raw.close();
    final outcome = await testRunner(migrations: coreLibraryMigrations())
        .prepare(path);
    expect(outcome, isNot(isA<LibraryOpened>()));
    expect(userVersionOf(path), 14);
  });

  group('companion_texts', () {
    test('at most one text per book; replacing is explicit', () async {
      final db = await freshV5();
      addTearDown(db.close);
      _insertText(db, 't1', 'book-a');
      expect(() => _insertText(db, 't2', 'book-a'), throwsA(anything));
      // Explicit replace: unlink the old text, then link the new one.
      db.execute("UPDATE companion_texts SET book_id = NULL WHERE id = 't1'");
      _insertText(db, 't2', 'book-a');
      expect(
        db.select("SELECT id FROM companion_texts WHERE book_id = 'book-a'"),
        hasLength(1),
      );
    });

    test(
      'unlinked texts are many and whole_book_estimate defaults off',
      () async {
        final db = await freshV5();
        addTearDown(db.close);
        _insertText(db, 't1', null);
        _insertText(db, 't2', null);
        final rows = db.select(
          'SELECT whole_book_estimate FROM companion_texts',
        );
        expect(rows.map((r) => r['whole_book_estimate']), [0, 0]);
      },
    );

    test('rejects bad format, source kind and a link to a missing book', () async {
      final db = await freshV5();
      addTearDown(db.close);
      expect(
        () => db.execute(
          'INSERT INTO companion_texts (id, format, title, source_kind, size, '
          "sha256, converted_version, imported_at) VALUES ('x', 'pdf', 'T', "
          "'device', 1, 'a', 1, 1)",
        ),
        throwsA(anything),
      );
      expect(
        () => db.execute(
          'INSERT INTO companion_texts (id, format, title, source_kind, size, '
          "sha256, converted_version, imported_at) VALUES ('x', 'txt', 'T', "
          "'cloud', 1, 'a', 1, 1)",
        ),
        throwsA(anything),
      );
      expect(() => _insertText(db, 'x', 'no-such-book'), throwsA(anything));
    });

    test('deleting a book unlinks its text and removes its rows', () async {
      final db = await freshV5();
      addTearDown(db.close);
      _insertText(db, 't1', 'book-a');
      _insertText(db, 't2', 'book-b');
      for (final b in ['book-a', 'book-b']) {
        db
          ..execute(
            'INSERT INTO text_chapter_matches (book_id, audio_chapter_index, '
            "text_chapter_index, origin, confidence) VALUES ('$b', 0, 1, "
            "'auto', 0.9)",
          )
          ..execute(
            'INSERT INTO text_reading_positions (book_id, text_chapter, '
            "block_index, char_offset, updated_at) VALUES ('$b', 1, 2, 3, 1)",
          )
          ..execute(
            'INSERT INTO text_correction_points (book_id, audio_chapter_id, '
            "audio_ms, text_block, word_offset, created_at) VALUES ('$b', "
            "'c1', 1000, 4, 50, 1)",
          );
      }
      db.execute("DELETE FROM items WHERE id = 'book-a'");
      expect(db.select("SELECT book_id FROM companion_texts WHERE id = 't1'"), [
        {'book_id': null},
      ], reason: 'the text row stays as an unlinked text');
      for (final t in [
        'text_chapter_matches',
        'text_reading_positions',
        'text_correction_points',
      ]) {
        expect(db.select('SELECT book_id FROM $t').map((r) => r['book_id']), [
          'book-b',
        ], reason: t);
      }
      expect(
        db.select("SELECT book_id FROM companion_texts WHERE id = 't2'"),
        hasLength(1),
      );
    });
  });

  group('column checks and keys', () {
    test(
      'matches: origin, confidence range, unique per audio chapter',
      () async {
        final db = await freshV5();
        addTearDown(db.close);
        String ins(String origin, num conf, int idx) =>
            'INSERT INTO text_chapter_matches (book_id, audio_chapter_index, '
            "text_chapter_index, origin, confidence) VALUES ('book-a', $idx, "
            "NULL, '$origin', $conf)";
        db.execute(ins('manual', 1, 0));
        expect(() => db.execute(ins('manual', 1, 0)), throwsA(anything));
        expect(() => db.execute(ins('robot', 1, 1)), throwsA(anything));
        expect(() => db.execute(ins('auto', 1.5, 1)), throwsA(anything));
        expect(() => db.execute(ins('auto', -0.1, 1)), throwsA(anything));
        db.execute(ins('auto', 0, 1));
      },
    );

    test('positions: one per book, non-negative offsets', () async {
      final db = await freshV5();
      addTearDown(db.close);
      String ins(int block) =>
          'INSERT INTO text_reading_positions (book_id, text_chapter, '
          "block_index, char_offset, updated_at) VALUES ('book-a', 0, $block, "
          '0, 1)';
      db.execute(ins(0));
      expect(() => db.execute(ins(1)), throwsA(anything));
      expect(
        () => db.execute('UPDATE text_reading_positions SET block_index = -1'),
        throwsA(anything),
      );
    });

    test(
      'correction points: unique audio_ms per chapter, non-negative',
      () async {
        final db = await freshV5();
        addTearDown(db.close);
        String ins(int ms, int words) =>
            'INSERT INTO text_correction_points (book_id, audio_chapter_id, '
            "audio_ms, text_block, word_offset, created_at) VALUES ('book-a', "
            "'c1', $ms, 0, $words, 1)";
        db.execute(ins(1000, 10));
        expect(() => db.execute(ins(1000, 20)), throwsA(anything));
        expect(() => db.execute(ins(-1, 20)), throwsA(anything));
        expect(() => db.execute(ins(2000, -5)), throwsA(anything));
        db.execute(ins(2000, 20));
      },
    );
  });
}
