/// The switch "Find the place by listening" (change locate-by-listening,
/// design D9 and D9g): one setting of this device, on unless the listener has
/// turned it off, and asked about once before anything listens.
library;

import '../../../library/db/library_database.dart';
import '../../../library/settings_store.dart';

/// The settings key of the switch: `true`, `false`, or no row while the
/// listener has not chosen. Until LOC-612 "off" removed the row, so an old
/// installation without one was never asked, or was turned on and off again:
/// the two look the same, and both are asked once.
/// `isBackupSettingExcluded` leaves it out of backups: permission and language
/// data belong to the device, so the question comes once on a new one.
const String listeningSettingKey = 'companion.listening';

/// What the listener has said about listening on this device.
enum ListeningChoice {
  /// Nothing yet: Golpo asks when the text of a book is first shown.
  unasked,

  /// Yes.
  on,

  /// No, or the question was left without an answer.
  off,
}

/// Reads and writes the switch in the settings store.
final class ListeningSetting {
  /// The switch on [settings].
  const ListeningSetting(this._settings);

  final SettingsStore _settings;

  /// What the listener has chosen; unasked also for a value nobody can read.
  Future<ListeningChoice> choice() async =>
      switch (await _settings.getBool(listeningSettingKey)) {
        null => ListeningChoice.unasked,
        true => ListeningChoice.on,
        false => ListeningChoice.off,
      };

  /// Stores a choice.
  Future<void> setOn({required bool on}) =>
      _settings.setBool(listeningSettingKey, on);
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
