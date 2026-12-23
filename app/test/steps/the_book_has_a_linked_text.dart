import 'package:flutter_test/flutter_test.dart';

import '../support/player_text_harness.dart';

/// Usage: the book {'Dracula'} has a linked text
Future<void> theBookHasALinkedText(WidgetTester tester, String book) async {
  playerTextScenario.linked = true;
}
