import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/log/plugin_log_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../support/plugin_log_harness.dart';

/// Usage: the user opens that request at {320} points width and {200} percent text
Future<void> theUserOpensThatRequestAtPointsWidthAndPercentText(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  await pumpPluginLog(
    tester,
    scenarioLog,
    size: Size(param1.toDouble(), 640),
    textScale: param2 / 100,
  );
  final row = find.byKey(logRowKey(scenarioLog.entries.single.id));
  await tester.scrollUntilVisible(
    row,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  // Its middle may be below the screen at this size.
  await tester.tapAt(tester.getTopLeft(row) + const Offset(40, 20));
  await tester.pumpAndSettle();
}
