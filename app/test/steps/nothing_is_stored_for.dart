import 'package:flutter_test/flutter_test.dart';

import '../support/secret_settings_harness.dart';

/// Usage: nothing is stored for {'torboxApiKey'}
Future<void> nothingIsStoredFor(WidgetTester tester, String param1) async {
  expect(keychainHolds('LibriVox', param1), isFalse);
  expect(await storedSecret('LibriVox', param1), isNull);
}
