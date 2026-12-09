import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/features/settings/theme_mode_store.dart';
import 'package:golpo/theme/font_licenses.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicenses();
  // The one local read before the first frame, so an explicit theme choice
  // never flashes the wrong theme.
  final store = SharedPreferencesThemeModeStore();
  final themeMode = await loadThemeMode(store);
  // Read once too, so the About section shows the real version from the start.
  final appInfo = await loadAppInfo();
  runApp(
    ProviderScope(
      overrides: [
        appInfoProvider.overrideWithValue(appInfo),
        themeModeStoreProvider.overrideWithValue(store),
        initialThemeModeProvider.overrideWithValue(themeMode),
      ],
      child: const GolpoApp(),
    ),
  );
}
