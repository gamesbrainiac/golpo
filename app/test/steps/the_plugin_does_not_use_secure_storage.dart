import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the plugin does not use secure storage
Future<void> thePluginDoesNotUseSecureStorage(WidgetTester tester) async {
  pluginScenario.consent.secureStorage = false;
}
