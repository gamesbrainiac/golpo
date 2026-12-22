import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';

import '../support/book_a11y_harness.dart';
import '../support/player_ui_harness.dart';
import '../support/search_a11y_harness.dart';

/// Usage: a screen reader focuses each action
Future<void> aScreenReaderFocusesEachAction(WidgetTester tester) async {
  ensureScreenReader(tester);
  await tester.pumpAndSettle();
  searchA11y.actionNodes = [buttonNode(tester, pluginBookPrimaryKey)];
}
