import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_secret_row.dart';

import '../support/secret_settings_harness.dart';

/// Usage: the user opens {'TorBox API key'} and taps Save with an empty or all-space field
Future<void> theUserOpensAndTapsSaveWithAnEmptyOrAllspaceField(
  WidgetTester tester,
  String param1,
) async {
  await openSecretSheet(tester, param1);
  await tapKey(tester, secretSaveKey);
  await typeSecret(tester, '   ');
  await tapKey(tester, secretSaveKey);
}
