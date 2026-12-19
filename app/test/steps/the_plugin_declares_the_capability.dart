import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the plugin {'Gutenberg'} declares the capability {'texts'}
Future<void> thePluginDeclaresTheCapability(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  pluginScenario
      .plugin(param1)
      .capabilities
      .add(PluginCapability.values.firstWhere((c) => c.wireName == param2));
}
