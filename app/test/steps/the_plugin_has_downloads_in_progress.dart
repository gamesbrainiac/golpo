import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';
import '../support/remove_downloads_harness.dart';

/// Usage: the plugin {'Mock Store'} has {3} downloads in progress
Future<void> thePluginHasDownloadsInProgress(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  pluginScenario.plugin(param1);
  removeScenarioDownloads.inProgress[pluginScenario.plugin(param1).id] = param2
      .toInt();
}
