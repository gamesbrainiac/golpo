/// Key/value settings stored in the library database's `settings` table.
///
/// Unknown keys are preserved. A newer app version may write keys this version
/// does not understand (after a downgrade, or when a backup from a newer build
/// is restored). The store therefore never deletes or rewrites a row it was not
/// asked to change: [SettingsStore.setString] and [SettingsStore.remove] touch
/// exactly one key, and [SettingsStore.readAll] returns every row, including
/// keys this version never reads. Dropping such rows would silently lose the
/// newer version's settings the next time the user opened the newer app.
///
/// Values are opaque text. Typed helpers store their value as text and return
/// null, instead of throwing, when a stored value does not parse. The raw text
/// stays readable through [SettingsStore.getString].
library;

import 'db/library_database.dart';

/// Longest accepted setting key, in characters.
const int maxSettingKeyLength = 200;

final _controlCharacters = RegExp(r'[\u0000-\u001F\u007F-\u009F]');

/// Reads and writes settings by key. Writing one key never changes another.
abstract interface class SettingsStore {
  /// The raw stored text of [key], or null when the key is not set.
  Future<String?> getString(String key);

  /// Stores [value] under [key], replacing any previous value.
  Future<void> setString(String key, String value);

  /// The integer stored under [key], or null when unset or not an integer.
  Future<int?> getInt(String key);

  /// Stores [value] under [key] as decimal text.
  Future<void> setInt(String key, int value);

  /// The boolean stored under [key] (`true` or `false`), or null when unset
  /// or not a boolean.
  Future<bool?> getBool(String key);

  /// Stores [value] under [key] as `true` or `false`.
  Future<void> setBool(String key, bool value);

  /// The finite double stored under [key], or null when unset or not a finite
  /// number.
  Future<double?> getDouble(String key);

  /// Stores [value] under [key]. Throws [ArgumentError] for NaN or infinity.
  Future<void> setDouble(String key, double value);

  /// Deletes [key] only. Other keys, known or not, are left as they are.
  Future<void> remove(String key);

  /// Every stored key and its raw text, including keys this version does not
  /// know.
  Future<Map<String, String>> readAll();

  /// Emits the raw text of [key] now and after each change; null while the key
  /// is unset. The stream may repeat a value when unrelated settings change.
  Stream<String?> watchString(String key);
}

/// [SettingsStore] on the `settings` table of a [LibraryDatabase].
///
/// Keys must be non-empty, at most [maxSettingKeyLength] characters and free
/// of control characters; anything else throws [ArgumentError]. Values may be
/// any string, including the empty string.
final class DriftSettingsStore implements SettingsStore {
  /// Creates the store on [_db].
  const DriftSettingsStore(this._db);

  final LibraryDatabase _db;

  /// Throws [ArgumentError] unless [key] is a valid setting key.
  static void checkKey(String key) {
    if (key.isEmpty) {
      throw ArgumentError.value(key, 'key', 'Must not be empty');
    }
    if (key.length > maxSettingKeyLength) {
      throw ArgumentError.value(
        key,
        'key',
        'Must be at most $maxSettingKeyLength characters',
      );
    }
    if (_controlCharacters.hasMatch(key)) {
      throw ArgumentError.value(
        key,
        'key',
        'Must not contain control characters',
      );
    }
  }

  @override
  Future<String?> getString(String key) async {
    checkKey(key);
    return (await (_db.select(
      _db.settings,
    )..where((s) => s.key.equals(key))).getSingleOrNull())?.value;
  }

  @override
  Future<void> setString(String key, String value) async {
    checkKey(key);
    // Upsert of one row: no other row is read, changed or deleted.
    await _db
        .into(_db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion.insert(key: key, value: value),
        );
  }

  @override
  Future<int?> getInt(String key) async =>
      int.tryParse(await getString(key) ?? '');

  @override
  Future<void> setInt(String key, int value) => setString(key, '$value');

  @override
  Future<bool?> getBool(String key) async => switch (await getString(key)) {
    'true' => true,
    'false' => false,
    _ => null,
  };

  @override
  Future<void> setBool(String key, bool value) =>
      setString(key, value ? 'true' : 'false');

  @override
  Future<double?> getDouble(String key) async {
    final parsed = double.tryParse(await getString(key) ?? '');
    return parsed != null && parsed.isFinite ? parsed : null;
  }

  @override
  Future<void> setDouble(String key, double value) async {
    if (!value.isFinite) {
      throw ArgumentError.value(value, 'value', 'Must be a finite number');
    }
    await setString(key, '$value');
  }

  @override
  Future<void> remove(String key) async {
    checkKey(key);
    await (_db.delete(_db.settings)..where((s) => s.key.equals(key))).go();
  }

  @override
  Future<Map<String, String>> readAll() async {
    final rows = await _db.select(_db.settings).get();
    return {for (final row in rows) row.key: row.value};
  }

  @override
  Stream<String?> watchString(String key) {
    checkKey(key);
    return (_db.select(_db.settings)..where((s) => s.key.equals(key)))
        .watchSingleOrNull()
        .map((row) => row?.value);
  }
}
