import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: an unverified plugin declaring the capabilities {'account'}
Future<void> anUnverifiedPluginDeclaringTheCapabilities(
  WidgetTester tester,
  String param1,
) async {
  pluginScenario.consent
    ..capabilities = [param1]
    ..unsigned = true;
}
