import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: a screen reader focuses the plugin row of {'Mock Store'}
Future<void> aScreenReaderFocusesThePluginRowOf(
  WidgetTester tester,
  String param1,
) async {
  await focusPluginNode(tester, param1, row: true);
}
