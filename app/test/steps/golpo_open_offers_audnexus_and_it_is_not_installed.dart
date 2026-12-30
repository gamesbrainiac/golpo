import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: Golpo Open offers Audnexus and it is not installed
Future<void> golpoOpenOffersAudnexusAndItIsNotInstalled(
  WidgetTester tester,
) async {
  pluginScenario.offerOpenEditionPlugins();
  pluginScenario.plugins.clear();
}
