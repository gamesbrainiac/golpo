import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the user opens {'Add plugin'}
Future<void> theUserOpens(WidgetTester tester, String param1) async {
  if (param1 != 'Add plugin') fail('no screen is known as "$param1"');
  await openPluginScreen(tester, addScreenLocation);
}
