import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';

import '../support/player_harness.dart';
import '../support/player_text_harness.dart';

/// Usage: the Text tab opens
///
/// Notes the audio backend's calls, then chooses Text in the player.
Future<void> theTextTabOpens(WidgetTester tester) async {
  playerTextScenario.callsBefore = List.of(testPlayer.backend.calls);
  await tapTab(tester, playerTabTextKey);
}
