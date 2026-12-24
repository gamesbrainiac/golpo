/// The three download notification types and their switches (task 3.26 of
/// add-search-and-downloads, design D16).
library;

import '../../library/settings_store.dart';

/// A kind of download notification, each with its own switch in Settings and
/// its own Android channel.
enum DownloadNotificationType {
  /// The ongoing queue summary while transfers run.
  progress('downloads.notify.progress'),

  /// "Dracula is ready".
  finished('downloads.notify.finished'),

  /// An entry that needs the user: sign in, storage, retry.
  attention('downloads.notify.attention');

  const DownloadNotificationType(this.settingKey);

  /// The key of the switch in the library settings store. Never rename one
  /// once shipped. Unlike the download network settings, these keys are NOT
  /// excluded from backups: they are a preference about the user, not about
  /// this device's network, like the sleep timer's notification switch.
  final String settingKey;
}

/// The three switches, read from and written to the library settings store.
///
/// Every switch is on when nothing is stored; only an "off" is stored, so a
/// switch turned back on leaves no row. Each read goes to the store, so a
/// change applies to the next notification at once.
final class DownloadNotificationSettings {
  /// Creates the settings over [store].
  const DownloadNotificationSettings(this._store);

  final SettingsStore _store;

  /// Whether [type] may post; a failing store reads as on, because a
  /// notification is only ever an extra and the default is on.
  Future<bool> isOn(DownloadNotificationType type) async {
    try {
      return await _store.getBool(type.settingKey) ?? true;
    } on Object {
      return true;
    }
  }

  /// Every switch, in one read.
  Future<Map<DownloadNotificationType, bool>> all() async => {
    for (final type in DownloadNotificationType.values) type: await isOn(type),
  };

  /// Turns [type] on or off.
  Future<void> setOn(DownloadNotificationType type, {required bool on}) => on
      ? _store.remove(type.settingKey)
      : _store.setBool(type.settingKey, false);
}
