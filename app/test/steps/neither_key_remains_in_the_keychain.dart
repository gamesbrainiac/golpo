import 'package:flutter_test/flutter_test.dart';

import '../support/secret_settings_harness.dart';

/// Usage: neither key remains in the keychain
Future<void> neitherKeyRemainsInTheKeychain(WidgetTester tester) async {
  final world = await wipeWorldOf(tester, 'LibriVox');
  // Nothing of the plugin is left under its secret setting names.
  expect(world.keychainItems(), isEmpty);
  // A fresh install of the same plugin shows both rows as "Not set".
  await tester.runAsync(() async {
    await world.install(declaredSecrets('LibriVox'));
    for (final key in declaredSecretKeys('LibriVox')) {
      expect(await world.isSet(key), isFalse);
    }
  });
  expect(world.keychainItems(), isEmpty);
}
