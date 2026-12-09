import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/app.dart';
import 'package:golpo/bootstrap.dart';
import 'package:golpo/features/settings/theme_mode_store.dart';
import 'package:golpo/theme/font_licenses.dart';

/// Keep this function free of awaits other than `bootstrap`; see its doc
/// comment for the startup rule (`test/startup_test.dart` enforces it).
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicenses();
  final overrides = await bootstrap(store: SharedPreferencesThemeModeStore());
  runApp(ProviderScope(overrides: overrides, child: const GolpoApp()));
}
