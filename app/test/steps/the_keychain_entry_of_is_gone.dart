import 'package:flutter_test/flutter_test.dart';

import '../support/secret_settings_harness.dart';

/// Usage: the keychain entry of {'premiumizeApiKey'} is gone
Future<void> theKeychainEntryOfIsGone(
  WidgetTester tester,
  String param1,
) async {
  expect(keychainHolds('LibriVox', param1), isFalse);
}
