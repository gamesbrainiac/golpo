import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: an unsigned plugin package
Future<void> anUnsignedPluginPackage(WidgetTester tester) async {
  pluginScenario.consent.unsigned = true;
}
