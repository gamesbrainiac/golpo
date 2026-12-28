/// The `playback` library feature: the `playback_settings` table (version 1)
/// and the `playback_bookmarks` table (version 2).
library;

import 'package:drift/drift.dart' show TableUpdate, Variable;

import '../../library/db/library_database.dart';
import '../../library/db/library_feature.dart';
import '../../library/db/migrations/library_migration.dart';
import 'drift_bookmark_store.dart';
import 'drift_playback_settings_store.dart';
import 'playback_backup_sections.dart';

/// The feature id (also the prefix of its tables and its backup section).
const String playbackFeatureId = 'playback';

/// Name of the step that creates `playback_settings` and moves the settings
/// the first builds kept in the library's `settings` table.
const String playbackSettingsStepName = 'playback_m0001_settings';

/// Name of the version 2 step that creates `playback_bookmarks` (book id with
/// `ON DELETE CASCADE` to `items`, position in ms, created time in ms, note,
/// kind, and an index on book id and position).
const String playbackBookmarksStepName = 'playback_m0002_bookmarks';

/// The library's old `settings` keys (written by the earlier
/// `LibraryPlaybackSettingsStore`) and the `playback_settings` keys they
/// move to.
const Map<String, String> legacyPlaybackSettingKeys = {
  'playback.defaultSpeedHundredths': PlaybackSettingKeys.defaultSpeedHundredths,
  'playback.volumeBoost': PlaybackSettingKeys.volumeBoost,
  'playback.smartRewind': PlaybackSettingKeys.smartRewind,
};

/// The playback feature to register before opening the library database:
///
/// ```dart
/// late final LibraryDatabase db;
/// final registry = LibraryFeatureRegistry()
///   ..register(playbackLibraryFeature(database: () => db));
/// db = openLibraryDatabase(path, features: registry);
/// ```
///
/// Pass the same [LibraryFeatureRegistry] to `DriftLibraryRepository`.
///
/// **Table shape.** `playback_settings (key TEXT PRIMARY KEY, value TEXT NOT
/// NULL)`: a key/value table rather than one typed row, because the design
/// gives playback more settings in later tasks (auto-play next, mixing,
/// notification switches, automatic bookmark switches) and a new setting then
/// needs no migration; values are small texts with the encodings of
/// [PlaybackSettingKeys]. Typing lives in [DriftPlaybackSettingsStore].
///
/// **Migration.** Version 1 creates the table, then moves each key of
/// [legacyPlaybackSettingKeys] that exists in the core `settings` table (copy,
/// then delete the old row) in the step's own transaction, so a failure
/// restores the pre-migration copy with the old keys still in place.
///
/// **Backup.** When [database] is given, the settings are the optional backup
/// section `playback` and the bookmarks the section `bookmarks` (both version
/// 1, see `playback_backup_sections.dart`), exported and restored. It is a function because the registry must exist before the
/// database does.
LibraryFeature playbackLibraryFeature({LibraryDatabase Function()? database}) =>
    LibraryFeature(
      id: playbackFeatureId,
      tables: const ['playback_settings', bookmarksTable],
      bookTables: const {bookmarksTable: 'book_id'},
      onTimelineMoved: (db, move) async {
        await db.customUpdate(
          'UPDATE $bookmarksTable SET book_id = ?1, '
          'position_ms = position_ms + ?2 WHERE book_id = ?3 '
          'AND position_ms >= ?4 AND (?5 IS NULL OR position_ms < ?5)',
          variables: [
            Variable.withString(move.toBookId),
            Variable.withInt(move.offsetMs),
            Variable.withString(move.fromBookId),
            Variable.withInt(move.fromStartMs),
            move.fromEndMs == null
                ? const Variable<int>(null)
                : Variable.withInt(move.fromEndMs!),
          ],
          updates: const {},
        );
        db.notifyUpdates({const TableUpdate(bookmarksTable)});
      },
      onPositionsMapped: (db, bookId, map) async {
        final rows = await db
            .customSelect(
              'SELECT id, position_ms FROM $bookmarksTable WHERE book_id = ?',
              variables: [Variable.withString(bookId)],
            )
            .get();
        for (final r in rows) {
          await db.customUpdate(
            'UPDATE $bookmarksTable SET position_ms = ? WHERE id = ?',
            variables: [
              Variable.withInt(map(r.read<int>('position_ms'))),
              Variable.withInt(r.read<int>('id')),
            ],
            updates: const {},
          );
        }
        db.notifyUpdates({const TableUpdate(bookmarksTable)});
      },
      steps: [
        LibraryMigrationStep(
          toVersion: 1,
          name: playbackSettingsStepName,
          apply: (db) async {
            await db.execute(
              'CREATE TABLE playback_settings ('
              'key TEXT NOT NULL PRIMARY KEY, '
              'value TEXT NOT NULL)',
            );
            for (final MapEntry(key: old, value: key)
                in legacyPlaybackSettingKeys.entries) {
              final rows = await db.select(
                'SELECT value FROM settings WHERE key = ?',
                [old],
              );
              if (rows.isEmpty) continue;
              await db.execute(
                'INSERT INTO playback_settings (key, value) VALUES (?, ?)',
                [key, rows.first['value']],
              );
              await db.execute('DELETE FROM settings WHERE key = ?', [old]);
            }
          },
        ),
        LibraryMigrationStep(
          toVersion: 2,
          name: playbackBookmarksStepName,
          apply: (db) async {
            await db.execute(
              'CREATE TABLE $bookmarksTable ('
              'id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
              'book_id TEXT NOT NULL REFERENCES items (id) '
              'ON DELETE CASCADE, '
              'position_ms INTEGER NOT NULL CHECK (position_ms >= 0), '
              'created_at INTEGER NOT NULL, '
              'note TEXT, '
              "kind TEXT NOT NULL CHECK (kind IN ('manual', 'automatic')))",
            );
            await db.execute(
              'CREATE INDEX playback_bookmarks_book_position '
              'ON $bookmarksTable (book_id, position_ms)',
            );
          },
        ),
      ],
      backupSections: [
        if (database != null) ...[
          bookmarksBackupSection(database),
          playbackSettingsBackupSection(database),
        ],
      ],
    );
