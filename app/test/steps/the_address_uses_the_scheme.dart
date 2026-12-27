import 'package:flutter_test/flutter_test.dart';

import '../support/sign_in_harness.dart';

/// Usage: the address uses the scheme {'golpo-plugin'}
Future<void> theAddressUsesTheScheme(WidgetTester tester, String param1) async {
  expect(
    callbackScenarioAddress,
    '$param1://callback/${callbackScenarioPlugin!.id}',
  );
}
