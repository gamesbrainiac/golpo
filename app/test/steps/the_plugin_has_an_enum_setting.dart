import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the plugin {'Mock Store'} has an enum setting {'region'}
Future<void> thePluginHasAnEnumSetting(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  pluginScenario.plugin(param1).settings = [enumSetting(param2)];
}
