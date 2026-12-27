import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/log/plugin_log_screen.dart';
import 'package:golpo/features/plugins/log/plugin_log_text.dart';

import '../support/plugin_log_harness.dart';

/// Usage: the user narrows the activity log to failed requests
Future<void> theUserNarrowsTheActivityLogToFailedRequests(
  WidgetTester tester,
) async {
  await pumpPluginLog(tester, scenarioLog);
  await tester.tap(find.byKey(logFilterKey(LogFilter.failed)));
  await tester.pumpAndSettle();
}
