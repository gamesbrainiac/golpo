/// [PlaybackSettingsStore] on the library's key/value `settings` table.
library;

import '../../library/db/library_database.dart';
import '../playback_settings_store.dart';
import '../playback_speed.dart';
import '../smart_rewind_policy.dart';

/// Keeps the global playback settings in the `settings` table: the default
/// speed under [key] as the text of the speed in hundredths (for example
/// `125`), the boost under [boostKey] (`1` or `0`) and the smart rewind
/// policy under [smartRewindKey] (see `SmartRewindPolicy.encode`).
final class LibraryPlaybackSettingsStore implements PlaybackSettingsStore {
  /// Creates the store on [db].
  const LibraryPlaybackSettingsStore(this.db);

  /// The settings key.
  static const key = 'playback.defaultSpeedHundredths';

  /// The volume boost key.
  static const boostKey = 'playback.volumeBoost';

  /// The smart rewind policy key.
  static const smartRewindKey = 'playback.smartRewind';

  /// The library database.
  final LibraryDatabase db;

  Future<String?> _read(String k) async {
    final row = await (db.select(
      db.settings,
    )..where((s) => s.key.equals(k))).getSingleOrNull();
    return row?.value;
  }

  Future<void> _write(String k, String value) => db
      .into(db.settings)
      .insertOnConflictUpdate(SettingsCompanion.insert(key: k, value: value));

  @override
  Future<PlaybackSpeed> defaultSpeed() async {
    final hundredths = int.tryParse(await _read(key) ?? '');
    return hundredths == null
        ? PlaybackSpeed.normal
        : PlaybackSpeed.fromHundredths(hundredths);
  }

  @override
  Future<void> setDefaultSpeed(PlaybackSpeed speed) =>
      _write(key, '${speed.hundredths}');

  @override
  Future<bool> volumeBoost() async => await _read(boostKey) == '1';

  @override
  Future<void> setVolumeBoost({required bool on}) =>
      _write(boostKey, on ? '1' : '0');

  @override
  Future<SmartRewindPolicy> smartRewind() async {
    final text = await _read(smartRewindKey);
    if (text == null) return SmartRewindPolicy.standard();
    try {
      return SmartRewindPolicy.decode(text);
    } on FormatException {
      return SmartRewindPolicy.standard();
    }
  }

  @override
  Future<void> setSmartRewind(SmartRewindPolicy policy) =>
      _write(smartRewindKey, policy.encode());
}
