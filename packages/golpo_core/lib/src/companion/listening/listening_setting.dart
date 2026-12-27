/// The switch "Find the place by listening" (change locate-by-listening,
/// design D9): one setting of this device, off until the listener turns it on.
library;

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
