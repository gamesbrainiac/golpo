import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';

/// Usage: the player is not opened
Future<void> thePlayerIsNotOpened(WidgetTester tester) async {
  expect(testLauncher.calls, isEmpty);
}
