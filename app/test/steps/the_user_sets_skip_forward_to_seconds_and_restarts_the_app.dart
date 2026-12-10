import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/playback_settings_screen.dart';

import '../support/player_ui_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the user sets skip forward to {45} seconds and restarts the app
///
/// Chooses the interval on the playback settings screen, then closes the app
/// and starts a fresh one on the same library and preferences.
Future<void> theUserSetsSkipForwardToSecondsAndRestartsTheApp(
  WidgetTester tester,
  num param1,
) async {
  await openPlaybackSettings(tester);
  await chooseSkipInterval(tester, skipForwardRowKey, param1.toInt());
  await restartGolpoApp(tester);
}
