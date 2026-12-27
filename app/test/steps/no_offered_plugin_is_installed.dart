import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: no offered plugin is installed
Future<void> noOfferedPluginIsInstalled(WidgetTester tester) async {
  expect(pluginScenario.plugins, isEmpty);
}
