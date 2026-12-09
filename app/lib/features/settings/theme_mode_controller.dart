import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/settings/theme_mode_store.dart';
import 'package:material_ui/material_ui.dart';

/// The store the theme mode is saved to. `main` overrides it with the
/// `shared_preferences` store.
final themeModeStoreProvider = Provider<ThemeModeStore>(
  (ref) => InMemoryThemeModeStore(),
);

/// The mode read from the store before the first frame. `main` overrides it so
/// an explicit choice never flashes the wrong theme.
final initialThemeModeProvider = Provider<ThemeMode>((ref) => ThemeMode.system);

/// The theme mode the app shows: System follows the platform brightness live.
final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ref.read(initialThemeModeProvider);

  /// Shows [mode] now and saves it. A failed save keeps the choice for this
  /// session only; nothing is logged because there is nothing to report.
  Future<void> select(ThemeMode mode) async {
    state = mode;
    try {
      await ref.read(themeModeStoreProvider).save(mode);
    } on Object {
      // The choice still applies until the app closes.
    }
  }
}
