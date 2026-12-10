import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/player_ui_harness.dart';

/// Usage: the output control is displayed
Future<void> theOutputControlIsDisplayed(WidgetTester tester) async {
  await ensurePlayerOpen(tester);
  await settlePlayer(tester);
  await tester.pumpAndSettle();
  expect(find.byKey(playerOutputKey), findsOneWidget);
}
