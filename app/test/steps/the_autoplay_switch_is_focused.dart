import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/playback_settings_screen.dart';

import '../support/player_ui_harness.dart';

/// Usage: the auto-play switch is focused
///
/// A screen reader lands on the auto-play switch of the playback settings;
/// the node it reads is kept for the step that checks what it says.
Future<void> theAutoplaySwitchIsFocused(WidgetTester tester) async {
  ensureScreenReader(tester);
  await openPlaybackSettings(tester);
  playerScenario.focusedNode = nodeOf(tester, autoPlaySwitchKey);
}
