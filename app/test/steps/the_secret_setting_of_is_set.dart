import 'package:flutter_test/flutter_test.dart';

import '../support/secret_settings_harness.dart';

/// Usage: the secret setting {'premiumizeApiKey'} of {'LibriVox'} is set
Future<void> theSecretSettingOfIsSet(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await seedSecret(param2, param1);
}
