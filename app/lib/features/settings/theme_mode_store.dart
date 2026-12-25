import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The first-frame cache of the chosen [ThemeMode].
///
/// The settings store (`theme_mode` key) is the source of truth since add-library
/// task 1.18; this small store only lets the first frame know the mode without
/// opening the library database. `ThemeModeNotifier` is its one writer.
abstract interface class ThemeModeStore {
  /// The stored mode, or null when nothing (or nothing recognisable) is
  /// stored.
  Future<ThemeMode?> load();

  Future<void> save(ThemeMode mode);
}

/// A [ThemeModeStore] on `shared_preferences`.
class SharedPreferencesThemeModeStore implements ThemeModeStore {
  SharedPreferencesThemeModeStore([SharedPreferencesAsync? preferences])
    : _preferences = preferences ?? SharedPreferencesAsync();

  /// The preference key.
  static const key = 'theme_mode';

  final SharedPreferencesAsync _preferences;

  @override
  Future<ThemeMode?> load() async {
    final name = await _preferences.getString(key);
    for (final mode in ThemeMode.values) {
      if (mode.name == name) return mode;
    }
    return null;
  }

  @override
  Future<void> save(ThemeMode mode) => _preferences.setString(key, mode.name);
}

/// A [ThemeModeStore] that keeps the value in memory only.
class InMemoryThemeModeStore implements ThemeModeStore {
  InMemoryThemeModeStore([this._mode]);

  ThemeMode? _mode;

  @override
  Future<ThemeMode?> load() async => _mode;

  @override
  Future<void> save(ThemeMode mode) async => _mode = mode;
}

/// Reads the stored mode, falling back to [ThemeMode.system] when nothing is
/// stored or the store fails.
Future<ThemeMode> loadThemeMode(ThemeModeStore store) async {
  try {
    return await store.load() ?? ThemeMode.system;
  } on Object {
    return ThemeMode.system;
  }
}
