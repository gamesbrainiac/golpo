import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// The name of the scenario's plugin that lists its websites.
const listingPlugin = 'Cloud Library';

/// Usage: an installed plugin that declares only {'api.example.org'}
Future<void> anInstalledPluginThatDeclaresOnly(
  WidgetTester tester,
  String param1,
) async {
  pluginScenario.plugin(listingPlugin)
    ..network = [param1]
    ..signIn = []
    ..secureStorage = true;
}
