import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the plugin row of {'Mock Store'} shows its toggle on
Future<void> thePluginRowOfShowsItsToggleOn(
  WidgetTester tester,
  String param1,
) async {
  expect(pluginSwitch(tester, param1).value, isTrue);
}
