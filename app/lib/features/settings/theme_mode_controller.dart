import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/settings/theme_mode_store.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// The FIRST-FRAME CACHE of the theme mode (the old `shared_preferences`
/// place). `main` overrides it. It exists only because the library database
/// may not be opened before the first frame (`test/startup_test.dart`); the
/// settings store holds the truth ([themeSettingsProvider]) and
/// [ThemeModeNotifier] is the only writer of both.
final themeModeStoreProvider = Provider<ThemeModeStore>(
  (ref) => InMemoryThemeModeStore(),
);

/// The settings store the theme mode is kept in (opens the library database,
/// so only after the first frame).
final themeSettingsProvider = FutureProvider<SettingsStore>(
  (ref) async =>
      DriftSettingsStore(await ref.watch(libraryDatabaseProvider.future)),
);

/// The mode read from the cache before the first frame. `main` overrides it so
/// an explicit choice never flashes the wrong theme.
final initialThemeModeProvider = Provider<ThemeMode>((ref) => ThemeMode.system);

/// The theme mode the app shows: System follows the platform brightness live.
final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

ThemeMode? _modeOf(String? name) {
  final recognised = parseThemeModeSetting(name);
  for (final mode in ThemeMode.values) {
    if (mode.name == recognised) return mode;
  }
  return null;
}

/// Shows the mode from the first-frame cache, then, once the library database
/// is open, imports an old cached choice into the settings store (once, never
/// over a value already there) and takes the store's value as the truth; a
/// restored backup calls [reloadFromStore].
class ThemeModeNotifier extends Notifier<ThemeMode> {
  ThemeMode? _cached;
  bool _chosen = false;
  int _writing = 0;

  @override
  ThemeMode build() {
    unawaited(_follow());
    return ref.read(initialThemeModeProvider);
  }

  Future<ThemeMode?> _readCache() async {
    try {
      return await ref.read(themeModeStoreProvider).load();
    } on Object {
      return null;
    }
  }

  Future<void> _writeCache(ThemeMode mode) async {
    if (_cached == mode) return;
    try {
      await ref.read(themeModeStoreProvider).save(mode);
      _cached = mode;
    } on Object {
      // The cache only saves a flash at the next start.
    }
  }

  Future<void> _follow() async {
    final SettingsStore settings;
    try {
      // The database opens only after the first frame (libraryDatabaseProvider
      // waits for it), so the first frame uses the cache value.
      settings = await ref.read(themeSettingsProvider.future);
    } on Object {
      return; // No library database: the cache value stays in force.
    }
    if (!ref.mounted) return;
    _cached = await _readCache();
    if (!ref.mounted) return;
    if (!_chosen) {
      try {
        await adoptLegacyThemeMode(settings, _cached?.name);
      } on Object {
        // Tried again at the next start; nothing was changed.
      }
    }
    if (!ref.mounted) return;
    await _apply(settings);
  }

  /// Takes the mode now in the settings store (a restored backup may have
  /// changed it), shows it and keeps the cache in step.
  Future<void> reloadFromStore() async {
    try {
      await _apply(await ref.read(themeSettingsProvider.future));
    } on Object {
      // The shown mode stays.
    }
  }

  Future<void> _apply(SettingsStore settings) async {
    final mode = _modeOf(await settings.getString(themeModeSettingKey));
    if (mode == null || _writing > 0 || !ref.mounted) return;
    if (mode != state) state = mode;
    await _writeCache(mode);
  }

  /// Shows [mode] now and saves it to the settings store, then to the cache.
  /// A failed save keeps the choice for this session only; nothing is logged
  /// because there is nothing to report.
  Future<void> select(ThemeMode mode) async {
    state = mode;
    _chosen = true;
    _writing++;
    try {
      final settings = await ref.read(themeSettingsProvider.future);
      await settings.setString(themeModeSettingKey, mode.name);
    } on Object {
      // The choice still applies until the app closes.
    } finally {
      _writing--;
    }
    if (ref.mounted) await _writeCache(mode);
  }
}
