import 'package:flutter_test/flutter_test.dart';

import '../support/secret_settings_harness.dart';

/// Usage: the stored value of {'premiumizeApiKey'} is deleted
Future<void> theStoredValueOfIsDeleted(
  WidgetTester tester,
  String param1,
) async {
  final world = await wipeWorldOf(tester, 'LibriVox');
  expect(world.keychainHolds(param1), isFalse);
  expect(world.keychainItems(), isEmpty);
  // Were it declared again, it would not come back.
  await tester.runAsync(() async {
    await world.install(declaredSecrets('LibriVox'), version: '1.2.0');
    expect(await world.isSet(param1), isFalse);
  });
}
