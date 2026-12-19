import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: a plugin declaring the capabilities {'texts'}
Future<void> aPluginDeclaringTheCapabilities(
  WidgetTester tester,
  String param1,
) async {
  pluginScenario.consent.capabilities = [param1];
}
