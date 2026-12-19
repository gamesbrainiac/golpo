import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: a plugin declaring the capabilities {'search'} and {'account'}
Future<void> aPluginDeclaringTheCapabilitiesAnd(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  pluginScenario.consent.capabilities = [param1, param2];
}
