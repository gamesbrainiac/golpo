import 'package:flutter_test/flutter_test.dart';

import '../support/secret_settings_harness.dart';

/// Usage: the row is at least {44} pt tall
Future<void> theRowIsAtLeastPtTall(WidgetTester tester, num param1) async {
  expect(
    secretRowHeight(tester, 'TorBox API key'),
    greaterThanOrEqualTo(param1),
  );
}
