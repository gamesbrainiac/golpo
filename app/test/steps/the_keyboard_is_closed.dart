import 'package:flutter_test/flutter_test.dart';

import '../support/keyboard_harness.dart';

/// Usage: the keyboard is closed
Future<void> theKeyboardIsClosed(WidgetTester tester) async {
  expect(textFieldFocused, isFalse);
  expect(keyboardIsUp(tester), isFalse);
}
