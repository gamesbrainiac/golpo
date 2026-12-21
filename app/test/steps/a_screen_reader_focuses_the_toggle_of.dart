import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_sources_sheet.dart';

import '../support/player_ui_harness.dart';
import '../support/plugin_ui_harness.dart';

/// Usage: a screen reader focuses the toggle of {'Mock Store'}
///
/// On the Search tab's sources sheet when it is open, else on the Plugins
/// screen.
Future<void> aScreenReaderFocusesTheToggleOf(
  WidgetTester tester,
  String param1,
) async {
  final key = searchSourceToggleKey(pluginScenario.plugin(param1).id);
  if (find.byKey(key).evaluate().isNotEmpty) {
    ensureScreenReader(tester);
    await tester.pump();
    playerScenario.focusedNode = tester.getSemantics(find.byKey(key));
    return;
  }
  await focusPluginNode(tester, param1, row: false);
}
