import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the app is left
Future<void> theAppIsLeft(WidgetTester tester) async {
  expect(systemPops, hasLength(1));
}
