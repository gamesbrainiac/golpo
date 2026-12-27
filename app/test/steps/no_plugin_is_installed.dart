import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: no plugin is installed
Future<void> noPluginIsInstalled(WidgetTester tester) async {
  pluginScenario.plugins.clear();
}
