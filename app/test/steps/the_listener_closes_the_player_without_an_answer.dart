import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener closes the player without an answer
Future<void> theListenerClosesThePlayerWithoutAnAnswer(
  WidgetTester tester,
) async {
  await listeningTab.reopen(tester);
}
