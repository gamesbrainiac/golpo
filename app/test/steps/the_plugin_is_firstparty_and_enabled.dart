import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the plugin {'Mock Store'} is first-party and enabled
Future<void> thePluginIsFirstpartyAndEnabled(
  WidgetTester tester,
  String param1,
) async {
  pluginScenario.plugin(param1)
    ..trust = PluginTrust.firstParty
    ..state = const PluginEnabled();
}
