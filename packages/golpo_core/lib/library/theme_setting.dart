/// The theme mode as a setting of the library settings store (add-library
/// task 1.18, design item 15).
///
/// Before the store existed, the app shell kept the mode (`system`, `light` or
/// `dark`) in the platform preferences under the same name. That place stays
/// as a first-frame cache (the library database may not open before the first
/// frame); the store is the source of truth and travels in backups like any
/// other user preference (it is not excluded by `isBackupSettingExcluded`).
library;

import 'settings_store.dart';

/// Settings key of the theme mode. Same spelling as the old preference key.
const String themeModeSettingKey = 'theme_mode';

/// The values the theme mode setting may hold (`ThemeMode.name` of Flutter).
const Set<String> themeModeSettingValues = {'system', 'light', 'dark'};

/// The recognised theme mode text of [raw], or null for nothing or junk.
String? parseThemeModeSetting(String? raw) =>
    raw != null && themeModeSettingValues.contains(raw) ? raw : null;

/// The one-time import of the mode the user chose before the store existed.
///
/// [legacy] is the old value (null when none or unreadable). A value already
/// in the store is never overwritten, even when it differs from [legacy] or is
/// unrecognised (it may come from a newer version). The only write is one
/// `setString`, so an interrupted run leaves either nothing or the finished
/// import, and running it again changes nothing.
///
/// Returns the recognised mode now in the store, or null when it holds none.
Future<String?> adoptLegacyThemeMode(
  SettingsStore store,
  String? legacy,
) async {
  final stored = await store.getString(themeModeSettingKey);
  if (stored != null) return parseThemeModeSetting(stored);
  final old = parseThemeModeSetting(legacy);
  if (old == null) return null;
  await store.setString(themeModeSettingKey, old);
  return old;
}
