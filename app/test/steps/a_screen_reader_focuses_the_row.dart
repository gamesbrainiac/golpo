import 'package:flutter_test/flutter_test.dart';

import '../support/secret_settings_harness.dart';

/// Usage: a screen reader focuses the {'TorBox API key'} row
Future<void> aScreenReaderFocusesTheRow(
  WidgetTester tester,
  String param1,
) async {
  await showSecretRow(tester, param1);
  secretFocus = secretRowNode(tester, param1);
}
