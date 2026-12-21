import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the search plugin {'Mock Store'} declares the domain {'catalogue.example.org'}
Future<void> theSearchPluginDeclaresTheDomain(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  pluginScenario.plugin(param1)
    ..capabilities = {PluginCapability.search}
    ..network = [param2];
}
