import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the texts plugin {'Project Gutenberg'} declares the domain {'gutenberg.example.org'}
Future<void> theTextsPluginDeclaresTheDomain(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  pluginScenario.plugin(param1)
    ..capabilities = {PluginCapability.texts}
    ..network = [param2];
}
