import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the device is offline
Future<void> theDeviceIsOffline(WidgetTester tester) async {
  pluginScenario.offline = true;
}
