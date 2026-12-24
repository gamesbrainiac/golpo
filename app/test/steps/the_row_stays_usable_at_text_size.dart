import 'package:flutter_test/flutter_test.dart';

import '../support/secret_settings_harness.dart';

/// Usage: the row stays usable at {200}% text size
Future<void> theRowStaysUsableAtTextSize(
  WidgetTester tester,
  num param1,
) async {
  await expectSecretRowUsableAtScale(tester, 'TorBox API key', param1 / 100);
}
