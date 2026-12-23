import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/playback_settings_screen.dart';

import '../support/player_ui_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the user turns off automatic bookmarks on play and restarts the app
///
/// Switches "Bookmark when playback starts" off on the playback settings
/// screen, then closes the app and starts a fresh one on the same library and
/// preferences.
Future<void> theUserTurnsOffAutomaticBookmarksOnPlayAndRestartsTheApp(
  WidgetTester tester,
) async {
  await openPlaybackSettings(tester);
  await tester.ensureVisible(find.byKey(bookmarkOnPlaySwitchKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(bookmarkOnPlaySwitchKey));
  await tester.pumpAndSettle();
  await restartGolpoApp(tester);
}
