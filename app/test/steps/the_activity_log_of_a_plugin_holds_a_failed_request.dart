import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_log_harness.dart';

/// Usage: the activity log of a plugin holds a failed request
Future<void> theActivityLogOfAPluginHoldsAFailedRequest(
  WidgetTester tester,
) async => startLogScenario([refusedEntry(1)]);
