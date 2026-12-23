import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';

import '../support/player_text_harness.dart';

/// Usage: the user opens the Text tab of {'Dracula'}
Future<void> theUserOpensTheTextTabOf(WidgetTester tester, String book) async {
  await openPlayerWithText(tester);
  await tapTab(tester, playerTabTextKey);
}
