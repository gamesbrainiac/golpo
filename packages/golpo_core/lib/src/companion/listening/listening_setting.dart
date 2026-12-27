/// The switch "Find the place by listening" (change locate-by-listening,
/// design D9): one setting of this device, off until the listener turns it on.
library;

import '../../../library/db/library_database.dart';
import '../../../library/settings_store.dart';

/// The settings key of the switch. A row exists only while the switch is on.
/// `isBackupSettingExcluded` leaves it out of backups: permission and language
/// data belong to the device, so a restored backup always starts with the
/// switch off.
const String listeningSettingKey = 'companion.listening';

/// Reads and writes the switch in the settings store.
final class ListeningSetting {
  /// The switch on [settings].
  const ListeningSetting(this._settings);

  final SettingsStore _settings;

  /// Whether the listener turned listening on; false when never set.
  Future<bool> isOn() async =>
      await _settings.getBool(listeningSettingKey) ?? false;

  /// Stores the switch. Off removes the row, so the default stands.
  Future<void> setOn({required bool on}) => on
      ? _settings.setBool(listeningSettingKey, true)
      : _settings.remove(listeningSettingKey);

  /// The switch now and after each change.
  Stream<bool> watch() => _settings
      .watchString(listeningSettingKey)
      .map((value) => value == 'true')
      .distinct();
}

/// The languages (BCP 47) of the texts that are linked to an audiobook, each
/// once, in a stable order; empty when no linked text says its language. The
/// switch asks the device about these first, and about the app's language only
/// when this is empty (design D3).
Future<List<String>> linkedTextLanguages(LibraryDatabase db) async {
  final rows = await db.select(db.companionTexts).get();
  return ({
    for (final row in rows)
      if (row.bookId != null && (row.language?.trim().isNotEmpty ?? false))
        row.language!.trim(),
  }.toList()..sort());
}
