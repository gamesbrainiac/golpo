import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the store edition offers its plugins and none is installed
Future<void> theStoreEditionOffersItsPluginsAndNoneIsInstalled(
  WidgetTester tester,
) async {
  pluginScenario.offerPlugins();
  pluginScenario.plugins.clear();
}
