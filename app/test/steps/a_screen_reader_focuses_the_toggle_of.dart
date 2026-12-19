import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: a screen reader focuses the toggle of {'Mock Store'}
Future<void> aScreenReaderFocusesTheToggleOf(
  WidgetTester tester,
  String param1,
) async {
  await focusPluginNode(tester, param1, row: false);
}
