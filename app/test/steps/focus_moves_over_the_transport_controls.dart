import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/player_ui_harness.dart';

/// Usage: focus moves over the transport controls
///
/// Walks the simulated accessibility traversal from the previous-chapter
/// control to the next-chapter control and keeps the nodes it passes.
Future<void> focusMovesOverTheTransportControls(WidgetTester tester) async {
  ensureScreenReader(tester);
  await ensurePlayerOpen(tester);
  final first = nodeOf(tester, playerPreviousChapterKey);
  final last = nodeOf(tester, playerNextChapterKey);
  playerScenario.walked = tester.semantics
      .simulatedAccessibilityTraversal(
        startNode: find.semantics.byPredicate((n) => n.id == first.id),
        endNode: find.semantics.byPredicate((n) => n.id == last.id),
      )
      .toList();
}
