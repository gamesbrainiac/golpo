import 'package:flutter_test/flutter_test.dart';

import '../support/player_text_harness.dart';

/// Usage: a book without a linked text
Future<void> aBookWithoutALinkedText(WidgetTester tester) async {
  playerTextScenario.linked = false;
  await openPlayerWithText(tester);
}
