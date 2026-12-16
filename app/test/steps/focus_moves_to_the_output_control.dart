import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/player_ui_harness.dart';

/// Usage: focus moves to the Output control
///
/// Opens the full-screen player and keeps the node a screen reader lands on.
Future<void> focusMovesToTheOutputControl(WidgetTester tester) async {
  await ensurePlayerOpen(tester);
  await settlePlayer(tester);
  await tester.pumpAndSettle();
  playerScenario.focusedNode = nodeOf(tester, playerOutputKey);
}
