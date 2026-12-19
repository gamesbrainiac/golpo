import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the Add plugin screen is open
Future<void> theAddPluginScreenIsOpen(WidgetTester tester) async {
  await openPluginScreen(tester, addScreenLocation);
}
