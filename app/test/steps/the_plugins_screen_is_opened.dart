import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';

import '../support/plugin_host_harness.dart';
import '../support/plugin_ui_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the Plugins screen is opened
Future<void> thePluginsScreenIsOpened(WidgetTester tester) async {
  await pumpGolpoApp(
    tester,
    location: pluginsLocation,
    overrides: [
      ...pluginHostOverrides(),
      if (hasPluginScenario) ...pluginScenario.overrides(),
    ],
  );
}
