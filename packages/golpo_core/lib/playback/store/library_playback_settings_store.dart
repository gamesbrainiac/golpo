/// [PlaybackSettingsStore] on the library's key/value `settings` table.
library;

import '../../library/db/library_database.dart';
import '../playback_settings_store.dart';
import '../playback_speed.dart';

/// Keeps the global default speed under [key] in the `settings` table, as
/// the text of the speed in hundredths (for example `125`).
final class LibraryPlaybackSettingsStore implements PlaybackSettingsStore {
  /// Creates the store on [db].
  const LibraryPlaybackSettingsStore(this.db);

  /// The settings key.
  static const key = 'playback.defaultSpeedHundredths';

  /// The library database.
  final LibraryDatabase db;

  @override
  Future<PlaybackSpeed> defaultSpeed() async {
    final row = await (db.select(
      db.settings,
    )..where((s) => s.key.equals(key))).getSingleOrNull();
    final hundredths = int.tryParse(row?.value ?? '');
    return hundredths == null
        ? PlaybackSpeed.normal
        : PlaybackSpeed.fromHundredths(hundredths);
  }

  @override
  Future<void> setDefaultSpeed(PlaybackSpeed speed) => db
      .into(db.settings)
      .insertOnConflictUpdate(
        SettingsCompanion.insert(key: key, value: '${speed.hundredths}'),
      );
}
