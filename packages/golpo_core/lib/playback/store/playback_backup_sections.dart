/// The optional backup sections of the playback feature: `bookmarks` and
/// `playback` (the global playback settings).
///
/// Per-book speed is a column of the library's progress, so the core
/// `progress` section already carries it; it is not repeated here.
library;

import 'package:drift/drift.dart' show Variable;

import '../../library/backup/backup_section.dart';
import '../../library/db/library_database.dart';
import '../bookmark.dart';
import '../bookmark_service.dart';
import 'drift_bookmark_store.dart';
import 'drift_playback_settings_store.dart';

/// Id of the bookmarks section.
const String bookmarksBackupSectionId = 'bookmarks';

/// Id of the settings section. It keeps the id the playback feature always
/// exported its settings under (ids are lower case, so not `playbackSettings`).
const String playbackSettingsBackupSectionId = 'playback';

/// Settings that describe this device or install, never restored.
const Set<String> _notRestoredSettings = {
  PlaybackSettingKeys.notificationPermissionAsked,
  PlaybackSettingKeys.nearbyDevicesAnswered,
};

const Set<String> _restorableSettings = {
  PlaybackSettingKeys.skipBackSeconds,
  PlaybackSettingKeys.skipForwardSeconds,
  PlaybackSettingKeys.defaultSpeedHundredths,
  PlaybackSettingKeys.volumeBoost,
  PlaybackSettingKeys.smartRewind,
  PlaybackSettingKeys.mixWithOthers,
  PlaybackSettingKeys.autoPlayNext,
  PlaybackSettingKeys.autoBookmarkOnPlay,
  PlaybackSettingKeys.autoBookmarkOnSkip,
  PlaybackSettingKeys.sleepFadeOut,
  PlaybackSettingKeys.shakeToExtend,
  PlaybackSettingKeys.sleepTimerNotifications,
  PlaybackSettingKeys.sleepAutoWindow,
};

/// The `bookmarks` section (version 1): `{"bookmarks": [{bookId, positionMs,
/// createdAtMs, kind, note}]}`, ordered by book, position and id. Unknown
/// fields are ignored on restore.
///
/// **Restore.** Only bookmarks of books this import wrote are restored (in
/// merge mode a book the library already held keeps its own bookmarks); the
/// others are dropped and counted in a note. Ids are never reused: rows get
/// new ids. A bookmark equal to an existing one in book, position, kind and
/// note is not added again (the library wins). Each book's automatic
/// bookmarks are then cut to [BookmarkService.maxAutomatic], oldest first.
BackupSection bookmarksBackupSection(LibraryDatabase Function() database) =>
    FunctionBackupSection(
      id: bookmarksBackupSectionId,
      version: 1,
      export: (_) async {
        final rows = await database()
            .customSelect(
              'SELECT book_id, position_ms, created_at, note, kind '
              'FROM $bookmarksTable ORDER BY book_id, position_ms, id',
            )
            .get();
        return BackupSectionExport({
          'bookmarks': [
            for (final r in rows)
              {
                'bookId': r.read<String>('book_id'),
                'positionMs': r.read<int>('position_ms'),
                'createdAtMs': r.read<int>('created_at'),
                'kind': r.read<String>('kind'),
                'note': r.readNullable<String>('note'),
              },
          ],
        });
      },
      restore: _restoreBookmarks,
    );

String _key(String book, int position, String kind, String? note) =>
    '$book\u0000$position\u0000$kind\u0000${note ?? ''}\u0001${note == null}';

Future<void> _restoreBookmarks(
  BackupSectionImport data,
  BackupRestoreContext context,
) async {
  final json = data.json;
  final list = json is Map ? json['bookmarks'] : null;
  if (list is! List) {
    throw const FormatException('The bookmarks section has no list');
  }
  final store = DriftBookmarkStore(context.database);
  final seen = <String>{};
  final loaded = <String>{};
  final touched = <String>{};
  var dropped = 0;
  var invalid = 0;
  for (final entry in list) {
    if (entry is! Map) {
      invalid++;
      continue;
    }
    final book = entry['bookId'];
    final position = entry['positionMs'];
    final created = entry['createdAtMs'];
    final kind = entry['kind'];
    final note = entry['note'];
    if (book is! String ||
        position is! int ||
        position < 0 ||
        created is! int ||
        (kind != 'manual' && kind != 'automatic') ||
        (note != null && note is! String)) {
      invalid++;
      continue;
    }
    if (!context.restoredBookIds.contains(book)) {
      dropped++;
      continue;
    }
    if (loaded.add(book)) {
      for (final b in await store.list(book)) {
        seen.add(_key(book, b.positionMs, b.kind.name, b.note));
      }
    }
    if (!seen.add(_key(book, position, kind as String, note as String?))) {
      continue;
    }
    try {
      await store.insert(
        bookId: book,
        positionMs: position,
        createdAt: DateTime.fromMillisecondsSinceEpoch(created, isUtc: true),
        kind: kind == 'manual' ? BookmarkKind.manual : BookmarkKind.automatic,
        note: note,
      );
      touched.add(book);
    } on BookmarkException {
      dropped++;
    }
  }
  for (final book in touched) {
    final excess =
        await store.count(book, kind: BookmarkKind.automatic) -
        BookmarkService.maxAutomatic;
    if (excess <= 0) continue;
    for (final old in await store.oldestAutomatic(book, limit: excess)) {
      await store.delete(old.id);
    }
  }
  if (dropped > 0) {
    context.note(
      '$dropped bookmark${dropped == 1 ? ' was' : 's were'} left out: '
      'the book was not restored by this import.',
    );
  }
  if (invalid > 0) {
    context.note(
      '$invalid unreadable bookmark${invalid == 1 ? '' : 's'} '
      '${invalid == 1 ? 'was' : 'were'} left out.',
    );
  }
}

/// The `playback` settings section (version 1): `{"settings": {key: text}}`.
///
/// **Restore.** Unknown keys, device-specific ones (prompt answers) and
/// non-text values are ignored. Merge keeps every setting the user already
/// has and adds the missing ones; replace applies the backup's values (a
/// setting the backup does not hold is kept).
BackupSection playbackSettingsBackupSection(
  LibraryDatabase Function() database,
) => FunctionBackupSection(
  id: playbackSettingsBackupSectionId,
  version: 1,
  export: (_) async => BackupSectionExport({
    'settings': await DriftPlaybackSettingsStore(database()).all(),
  }),
  restore: (data, context) async {
    final json = data.json;
    final settings = json is Map ? json['settings'] : null;
    if (settings is! Map) {
      throw const FormatException('The settings section has no settings');
    }
    final onConflict = context.mode == BackupImportMode.replace
        ? 'DO UPDATE SET value = excluded.value'
        : 'DO NOTHING';
    for (final MapEntry(:key, :value) in settings.entries) {
      if (key is! String ||
          value is! String ||
          _notRestoredSettings.contains(key) ||
          !_restorableSettings.contains(key)) {
        continue;
      }
      await context.database.customInsert(
        'INSERT INTO playback_settings (key, value) VALUES (?, ?) '
        'ON CONFLICT (key) $onConflict',
        variables: [Variable.withString(key), Variable.withString(value)],
      );
    }
  },
);
