import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_log_harness.dart';

/// Usage: the activity log of a plugin holds {10} requests, {2} of them failed, and {3} messages
Future<void> theActivityLogOfAPluginHoldsRequestsOfThemFailedAndMessages(
  WidgetTester tester,
  num param1,
  num param2,
  num param3,
) async {
  final requests = param1.toInt();
  startLogScenario([
    for (var i = requests + param3.toInt(); i > requests; i--) messageEntry(i),
    for (var i = requests; i >= 1; i--)
      if (i > param2)
        requestEntry(i)
      else if (i.isEven)
        requestEntry(i, status: 404)
      else
        refusedEntry(i),
  ]);
}
