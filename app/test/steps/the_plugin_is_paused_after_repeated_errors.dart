import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the plugin {'Flaky Search'} is paused after repeated errors
Future<void> thePluginIsPausedAfterRepeatedErrors(
  WidgetTester tester,
  String param1,
) async {
  final plugin = pluginScenario.plugin(param1);
  plugin.suspension = PluginSuspension(
    pluginId: plugin.id,
    reason: SuspensionReason.repeatedFaults,
    since: scenarioNow,
  );
}
