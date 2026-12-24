import 'package:flutter_test/flutter_test.dart';

import '../support/secret_settings_harness.dart';

/// Usage: the row {'TorBox API key'} shows {'Set'}
Future<void> theRowShows(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await showSecretRow(tester, param1);
  expect(secretRowState(tester, param1), param2);
  await expectNoTypedValueAnywhere(tester);
}
