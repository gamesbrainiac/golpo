import 'package:flutter/widgets.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';

import 'package:golpo/features/plugins/detail/plugin_acquisition_history.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart'
    show detailListKey;

import '../support/plugin_ui_harness.dart';
import '../support/player_ui_harness.dart';
import '../support/shell_harness.dart';

/// Usage: a screen reader focuses the history record of {'Dracula'}
///
/// Opens the detail screen of the scenario's plugin (once) and remembers the
/// semantics node of the record titled [param1] as the focus.
Future<void> aScreenReaderFocusesTheHistoryRecordOf(
  WidgetTester tester,
  String param1,
) async {
  ensureScreenReader(tester);
  final record = pluginScenario.acquisitionHistory.firstWhere(
    (a) => a.title == param1,
  );
  if (!golpoAppPumped) {
    await openPluginScreen(tester, detailLocationOf(record.pluginName));
  }
  final finder = find.byKey(acquisitionRecordKey(record.id));
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find.descendant(
      of: find.byKey(detailListKey),
      matching: find.byType(Scrollable),
    ),
  );
  await tester.pumpAndSettle();
  playerScenario.focusedNode = tester.getSemantics(finder);
}
