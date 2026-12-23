import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';
import '../support/search_harness.dart';

Future<void> theDeviceIsOffline(WidgetTester tester) async {
  pluginScenario.offline = true;
  searchScenario.connectivity.isOnline = false;
}
