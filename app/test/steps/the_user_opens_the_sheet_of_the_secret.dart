import 'package:flutter_test/flutter_test.dart';

import '../support/secret_settings_harness.dart';

/// Usage: the user opens the sheet of the secret {'TorBox API key'}
Future<void> theUserOpensTheSheetOfTheSecret(
  WidgetTester tester,
  String param1,
) async {
  await openSecretSheet(tester, param1);
}
