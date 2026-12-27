import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/log/plugin_log_screen.dart';

import '../support/plugin_log_harness.dart';

/// Usage: exactly the {2} failed requests are listed
Future<void> exactlyTheFailedRequestsAreListed(
  WidgetTester tester,
  num param1,
) async {
  final rows = {
    for (final e in scenarioLog.entries)
      if (find.byKey(logRowKey(e.id)).evaluate().isNotEmpty) e.id,
  };
  // The scenario gives the failed ones the first ids.
  expect(rows, {for (var i = 1; i <= param1; i++) i});
}
