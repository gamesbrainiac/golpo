import 'package:flutter_test/flutter_test.dart';

import '../support/update_check_harness.dart';

/// Usage: only the first start makes a request
Future<void> onlyTheFirstStartMakesARequest(WidgetTester tester) async {
  expect(updateCheckWorld.transport.requests, hasLength(1));
}
