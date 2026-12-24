import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_secret_row.dart';

import '../support/secret_settings_harness.dart';

/// Usage: the user opens {'TorBox API key'}, pastes a key and taps Save
Future<void> theUserOpensPastesAKeyAndTapsSave(
  WidgetTester tester,
  String param1,
) async {
  await openSecretSheet(tester, param1);
  // Surrounding white space is trimmed by the store.
  await typeSecret(tester, '  $sentinelKey  ');
  await expectNoTypedValueAnywhere(tester);
  await tapKey(tester, secretSaveKey);
}
