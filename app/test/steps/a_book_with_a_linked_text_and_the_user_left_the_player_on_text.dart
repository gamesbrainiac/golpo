import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';

import '../support/player_text_harness.dart';

/// Usage: a book with a linked text and the user left the player on Text
Future<void> aBookWithALinkedTextAndTheUserLeftThePlayerOnText(
  WidgetTester tester,
) async {
  playerTextScenario.linked = true;
  await openPlayerWithText(tester);
  await tapTab(tester, playerTabTextKey);
  await tester.tap(find.byKey(playerCloseKey));
  await tester.pumpAndSettle();
  expect(find.byType(FullScreenPlayer), findsNothing);
}
