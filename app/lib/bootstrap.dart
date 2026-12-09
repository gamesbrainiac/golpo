import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/features/settings/theme_mode_store.dart';
import 'package:material_ui/material_ui.dart';

/// How long each allowed pre-frame read may take before startup gives up on it
/// and shows the fallback (System theme, Unknown version). A hung platform
/// channel must never keep the first frame from being drawn.
const startupReadTimeout = Duration(milliseconds: 500);

/// Everything the app needs before its first frame, and nothing more.
///
/// THE RULE: the first frame waits only for the two fast local reads below
/// (the stored theme mode and the app version), each capped by [timeout].
/// Anything slow (opening the library database, loading plugins, scanning the
/// library, any network call) must start AFTER the first frame, behind a
/// loading state. `test/startup_test.dart` fails when this function awaits
/// anything else, so add new slow work in a provider the UI reads, never here.
///
/// The reads run in parallel, so the worst case is one [timeout], not two.
Future<List<Override>> bootstrap({
  required ThemeModeStore store,
  Future<AppInfo> Function() readAppInfo = loadAppInfo,
  Duration timeout = startupReadTimeout,
}) async {
  final (themeMode, appInfo) = await (
    loadThemeMode(store).timeout(timeout, onTimeout: () => ThemeMode.system),
    readAppInfo().timeout(timeout, onTimeout: () => AppInfo.unknown),
  ).wait;
  return [
    appInfoProvider.overrideWithValue(appInfo),
    themeModeStoreProvider.overrideWithValue(store),
    initialThemeModeProvider.overrideWithValue(themeMode),
  ];
}
