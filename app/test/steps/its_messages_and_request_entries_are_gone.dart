import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/log/plugin_log_text.dart';

import '../support/plugin_log_harness.dart';

/// Usage: its messages and request entries are gone
Future<void> itsMessagesAndRequestEntriesAreGone(WidgetTester tester) async {
  expect(scenarioLog.clears, 1);
  for (final filter in LogFilter.values) {
    expect(find.text(logFilterLabel(filter, 0)), findsOneWidget);
  }
  expect(find.text(logEmptyText), findsOneWidget);
}
