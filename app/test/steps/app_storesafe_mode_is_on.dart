import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: App Store-safe mode is on
Future<void> appStoresafeModeIsOn(WidgetTester tester) async {
  pluginScenario.storeSafe = true;
}
