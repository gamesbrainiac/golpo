import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/playback_settings_screen.dart';

import '../support/player_ui_harness.dart';

/// Usage: the fade-out switch is focused
///
/// A screen reader lands on the sleep timer's fade-out switch in the
/// playback settings; the node it reads is kept for the steps that check
/// what it says and how big it is.
Future<void> theFadeoutSwitchIsFocused(WidgetTester tester) async {
  ensureScreenReader(tester);
  await openPlaybackSettings(tester);
  playerScenario.focusedNode = nodeOf(tester, sleepFadeSwitchKey);
}
