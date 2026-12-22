import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';

import '../support/player_harness.dart';
import '../support/player_text_harness.dart';

/// Usage: the user selects Text
Future<void> theUserSelectsText(WidgetTester tester) async {
  playerTextScenario.callsBefore = List.of(testPlayer.backend.calls);
  await tapTab(tester, playerTabTextKey);
}
