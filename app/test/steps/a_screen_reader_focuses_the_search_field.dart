import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_text.dart';

import '../support/player_ui_harness.dart';
import '../support/search_harness.dart';
import '../support/shell_harness.dart';

/// Usage: a screen reader focuses the search field
Future<void> aScreenReaderFocusesTheSearchField(WidgetTester tester) async {
  if (!golpoAppPumped) {
    addSearchPlugin('Mock Store');
    await openSearchTab(tester);
  }
  ensureScreenReader(tester);
  await tester.pump();
  // The field's own node is a child of the widget that carries the key.
  playerScenario.focusedNode = tester.semantics
      .simulatedAccessibilityTraversal()
      .firstWhere((n) => n.label == SearchScreenText.fieldLabel);
}
