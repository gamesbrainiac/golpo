import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/app.dart';
import 'package:golpo/bootstrap.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/player/recap/summaries_ahead_starter.dart';
import 'package:golpo/features/player/text/reader/reader_boundary.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/settings/theme_mode_store.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo/licences/third_party_notices.dart';
import 'package:golpo/theme/font_licenses.dart';

/// Keep this function free of awaits other than `bootstrap`; see its doc
/// comment for the startup rule (`test/startup_test.dart` enforces it).
Future<void> main() async {
  checkFlavourDefines();
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicenses();
  registerThirdPartyNotices();
  installReaderErrorHook();
  final overrides = await bootstrap(store: SharedPreferencesThemeModeStore());
  runApp(
    ProviderScope(
      overrides: overrides,
      // A failed library open shows its error state with a retry button at
      // once; riverpod's automatic backoff retries would keep it "loading".
      retry: (_, _) => null,
      // Starts the plugin host in the background once the library
      // database is open (after the first frame); see its doc.
      // Builds and launches the download pipeline in the background once
      // its inputs are settled (task 3.37).
      // Builds companion texts and runs their start-up sweep in the
      // background once the library database is open (task TXT 1.28).
      // Makes summaries ahead of time when the user has switched that on.
      child: const PluginHostStarter(
        child: DownloadsStarter(
          child: CompanionTextStarter(
            child: SummariesAheadStarter(child: GolpoApp()),
          ),
        ),
      ),
    ),
  );
}
