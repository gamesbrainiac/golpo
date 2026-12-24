import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: a plugin declaring the secret settings {'torboxApiKey'} labelled {'TorBox API key'} and {'premiumizeApiKey'} labelled {'Premiumize API key'}
Future<void> aPluginDeclaringTheSecretSettingsLabelledAndLabelled(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
  String param4,
) async {
  pluginScenario.consent.secretSettings
    ..[param1] = param2
    ..[param3] = param4;
}
