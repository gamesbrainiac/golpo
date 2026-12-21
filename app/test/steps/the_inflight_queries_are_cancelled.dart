import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the in-flight queries are cancelled
Future<void> theInflightQueriesAreCancelled(WidgetTester tester) async {
  expect(searchScenario.port.calls, isNotEmpty);
  for (final call in searchScenario.port.calls) {
    expect(call.cancel.isCancelled, isTrue, reason: call.pluginId);
  }
}
