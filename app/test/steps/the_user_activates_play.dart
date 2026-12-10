import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the user activates play
///
/// Pauses the book first (it starts playing when it is opened), then
/// activates the control the way a screen reader does.
Future<void> theUserActivatesPlay(WidgetTester tester) async {
  ensureScreenReader(tester);
  await ensurePlayerOpen(tester);
  if (testPlayer.backend.status.isSounding) {
    performSemantics(tester, playerPlayPauseKey, SemanticsAction.tap);
    await settlePlayer(tester);
  }
  expect(nodeOf(tester, playerPlayPauseKey).label, 'Play');
  performSemantics(tester, playerPlayPauseKey, SemanticsAction.tap);
  await settlePlayer(tester);
}
