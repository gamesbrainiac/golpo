import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:material_ui/material_ui.dart';

import '../support/player_ui_harness.dart';

/// Usage: Golpo opens on the full-screen player for that book
Future<void> golpoOpensOnTheFullscreenPlayerForThatBook(
  WidgetTester tester,
) async {
  expect(find.byKey(playerCoverKey), findsOneWidget);
  expect(
    tester.widget<Text>(find.byKey(playerTitleKey)).data,
    playerScenario.title,
  );
}
