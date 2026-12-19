import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/player_ui_harness.dart';

/// Usage: the sleep timer control is focused
///
/// The player is open and a screen reader lands on the sleep timer control.
Future<void> theSleepTimerControlIsFocused(WidgetTester tester) async {
  await ensurePlayerOpen(tester);
  await tester.ensureVisible(find.byKey(playerSleepTimerKey));
  await tester.pumpAndSettle();
  playerScenario.focusedNode = nodeOf(tester, playerSleepTimerKey);
}
