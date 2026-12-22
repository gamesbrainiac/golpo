import 'package:flutter/widgets.dart' show Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';

import '../support/player_text_harness.dart';

/// Usage: the player opens for {'Dracula'} with the Text tab selected
Future<void> thePlayerOpensForWithTheTextTabSelected(
  WidgetTester tester,
  String param1,
) async {
  await settleText(tester);
  await tester.pumpAndSettle();
  expect(find.byType(FullScreenPlayer), findsOneWidget);
  expect(tester.widget<Text>(find.byKey(playerTitleKey)).data, param1);
  expect(tabLabel(tester, playerTabTextKey), 'Text, selected');
  expect(readerShowing, isTrue);
}
