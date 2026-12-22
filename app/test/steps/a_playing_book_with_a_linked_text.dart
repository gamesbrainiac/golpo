import 'package:flutter_test/flutter_test.dart';

import '../support/player_harness.dart';
import '../support/player_text_harness.dart';

/// Usage: a playing book with a linked text
Future<void> aPlayingBookWithALinkedText(WidgetTester tester) async {
  playerTextScenario.linked = true;
  await openPlayerWithText(tester);
  expect(testPlayer.backend.status.isSounding, isTrue);
}
