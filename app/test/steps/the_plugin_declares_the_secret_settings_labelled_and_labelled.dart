import 'package:flutter_test/flutter_test.dart';

import '../support/secret_settings_harness.dart';

/// Usage: the plugin {'LibriVox'} declares the secret settings {'torboxApiKey'} labelled {'TorBox API key'} and {'premiumizeApiKey'} labelled {'Premiumize API key'}
Future<void> thePluginDeclaresTheSecretSettingsLabelledAndLabelled(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
  String param4,
  String param5,
) async {
  declareSecretSettings(param1, param2, param3, param4, param5);
}
