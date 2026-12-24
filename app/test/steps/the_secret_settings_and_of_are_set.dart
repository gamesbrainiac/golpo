import 'package:flutter_test/flutter_test.dart';

import '../support/secret_settings_harness.dart';

/// Usage: the secret settings {'torboxApiKey'} and {'premiumizeApiKey'} of {'LibriVox'} are set
Future<void> theSecretSettingsAndOfAreSet(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  await seedSecret(param3, param1);
  await seedSecret(param3, param2);
  expect(keychainHolds(param3, param1), isTrue);
  expect(keychainHolds(param3, param2), isTrue);
}
