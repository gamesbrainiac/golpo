import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';

import '../support/book_a11y_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: a screen reader focuses the sign-in action
Future<void> aScreenReaderFocusesTheSigninAction(WidgetTester tester) async {
  ensureScreenReader(tester);
  await tester.pumpAndSettle();
  playerScenario.focusedNode = buttonNode(tester, pluginBookPrimaryKey);
}
