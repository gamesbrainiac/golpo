import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the plugin {'Example Books'} with version {'1.2.0'} is installed
Future<void> thePluginWithVersionIsInstalled(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  pluginScenario.plugin(param1).version = param2;
}
