import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the plugin {'Mock Store'} is enabled
Future<void> thePluginIsEnabled(WidgetTester tester, String param1) async {
  pluginScenario.plugin(param1).state = const PluginEnabled();
}
