import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_log_harness.dart';

/// Usage: the activity log of a plugin holds contents from the detailed log
Future<void> theActivityLogOfAPluginHoldsContentsFromTheDetailedLog(
  WidgetTester tester,
) async =>
    startLogScenario([detailedEntry(3), requestEntry(2), messageEntry(1)]);
