import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: an installed plugin that declares {'*'} and one that declares no website
Future<void> anInstalledPluginThatDeclaresAndOneThatDeclaresNoWebsite(
  WidgetTester tester,
  String param1,
) async {
  pluginScenario.plugin('Any Site')
    ..network = [param1, 'api.example.org']
    ..signIn = [];
  pluginScenario.plugin('No Site')
    ..network = []
    ..signIn = [];
}
