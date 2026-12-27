import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the installed plugin {'Mock Store'} may contact any website
Future<void> theInstalledPluginMayContactAnyWebsite(
  WidgetTester tester,
  String param1,
) async {
  pluginScenario.plugin(param1).network = ['*', 'api.mockstore.test'];
}
