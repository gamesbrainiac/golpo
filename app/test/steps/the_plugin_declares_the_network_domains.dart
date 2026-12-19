import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the plugin declares the network domains {'www.gutenberg.org'}
Future<void> thePluginDeclaresTheNetworkDomains(
  WidgetTester tester,
  String param1,
) async {
  pluginScenario.consent.network = [param1];
}
