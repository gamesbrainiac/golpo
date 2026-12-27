import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart' show PluginEnabled;

import '../support/plugin_ui_harness.dart';

/// Usage: the offered plugin {'LibriVox'} is installed and enabled
Future<void> theOfferedPluginIsInstalledAndEnabled(
  WidgetTester tester,
  String param1,
) async {
  final plugin = pluginScenario.plugins.single;
  expect(plugin.id, pluginScenario.offeredId(param1));
  expect(plugin.state, isA<PluginEnabled>());
}
