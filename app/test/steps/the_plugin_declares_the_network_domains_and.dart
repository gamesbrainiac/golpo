import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the plugin declares the network domains {'api.mockstore.test'} and {'cdn.mockstore.test'}
Future<void> thePluginDeclaresTheNetworkDomainsAnd(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  pluginScenario.consent.network = [param1, param2];
}
