/// A sample feature for the registration API tests and BDD steps: the shape
/// a real feature (bookmarks, playback settings) follows.
///
/// * `sample_notes`: references a book with a real cascading foreign key.
/// * `sample_tags`: no foreign key, cleaned up by the delete hook.
library;

import 'package:drift/drift.dart';
import 'package:golpo_core/golpo_core.dart';

/// The sample feature's own data access, written on the shared
/// [LibraryDatabase] with custom statements. Inside `db.transaction` they
/// join the transaction like any drift query.
final class SampleNotes {
  const SampleNotes(this._db);

  final LibraryDatabase _db;

  Future<void> add(String bookId, String text) => _db.customInsert(
    'INSERT INTO sample_notes (book_id, text) VALUES (?, ?)',
    variables: [Variable.withString(bookId), Variable.withString(text)],
  );

  Future<void> tag(String bookId, String tag) => _db.customInsert(
    'INSERT INTO sample_tags (book_id, tag) VALUES (?, ?)',
    variables: [Variable.withString(bookId), Variable.withString(tag)],
  );

  Future<List<String>> notesOf(String bookId) async => [
    for (final r
        in await _db
            .customSelect(
              'SELECT text FROM sample_notes WHERE book_id = ? ORDER BY id',
              variables: [Variable.withString(bookId)],
            )
            .get())
      r.read<String>('text'),
  ];

  Future<int> count(String table) async =>
      (await _db.customSelect('SELECT count(*) AS n FROM $table').getSingle())
          .read<int>('n');

  Future<List<String>> pinnedTexts() async => [
    for (final r
        in await _db
            .customSelect(
              'SELECT text FROM sample_notes WHERE pinned = 1 ORDER BY id',
            )
            .get())
      r.read<String>('text'),
  ];
}

/// Step names, for assertions.
const sampleV1 = 'sample_m0001_notes';
const sampleV2 = 'sample_m0002_pinned';

/// The sample feature. [maxVersion] 1 registers only the first step (the
/// feature as an older build shipped it).
LibraryFeature sampleFeature({
  int maxVersion = 2,
  bool failV2 = false,
  bool noCascade = false,
  bool strayTable = false,
  bool withHook = true,
  Future<void> Function(LibraryDatabase db, String bookId)? onDeleted,
  List<String>? hookLog,
}) {
  return LibraryFeature(
    id: 'sample',
    tables: const ['sample_notes', 'sample_tags'],
    bookTables: const {'sample_notes': 'book_id'},
    steps: [
      LibraryMigrationStep(
        toVersion: 1,
        name: sampleV1,
        apply: (db) async {
          await db.execute(
            'CREATE TABLE sample_notes ('
            'id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
            'book_id TEXT NOT NULL${noCascade ? '' : ' REFERENCES items (id) ON DELETE CASCADE'}, '
            'text TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE sample_tags (book_id TEXT NOT NULL, tag TEXT NOT NULL)',
          );
          if (strayTable) {
            await db.execute('CREATE TABLE sample_undeclared (x INTEGER)');
          }
        },
      ),
      if (maxVersion >= 2)
        LibraryMigrationStep(
          toVersion: 2,
          name: sampleV2,
          apply: (db) async {
            await db.execute(
              'ALTER TABLE sample_notes ADD COLUMN pinned INTEGER NOT NULL '
              'DEFAULT 0',
            );
            await db.execute(
              "UPDATE sample_notes SET pinned = 1 WHERE text LIKE '!%'",
            );
            if (failV2) throw StateError('sample step failed');
          },
        ),
    ],
    onBookDeleted: withHook
        ? (db, bookId) async {
            hookLog?.add(bookId);
            await onDeleted?.call(db, bookId);
            await db.customUpdate(
              'DELETE FROM sample_tags WHERE book_id = ?',
              variables: [Variable.withString(bookId)],
              updates: {},
            );
          }
        : null,
    backupSections: [
      FunctionBackupSection(
        id: 'sample',
        version: 1,
        export: (_) async => const BackupSectionExport({'notes': <Object?>[]}),
      ),
    ],
  );
}

/// A second, independent feature with one table.
LibraryFeature otherFeature({int maxVersion = 1}) => LibraryFeature(
  id: 'other',
  tables: const ['other_marks'],
  bookTables: const {'other_marks': 'book_id'},
  steps: [
    LibraryMigrationStep(
      toVersion: 1,
      name: 'other_m0001_marks',
      apply: (db) => db.execute(
        'CREATE TABLE other_marks (book_id TEXT NOT NULL REFERENCES items '
        '(id) ON DELETE CASCADE, at_ms INTEGER NOT NULL)',
      ),
    ),
    if (maxVersion >= 2)
      LibraryMigrationStep(
        toVersion: 2,
        name: 'other_m0002_label',
        apply: (db) =>
            db.execute('ALTER TABLE other_marks ADD COLUMN label TEXT'),
      ),
  ],
);
