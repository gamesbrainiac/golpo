import 'package:flutter_test/flutter_test.dart';

import '../support/keyboard_harness.dart';

/// Usage: the keyboard is still up
Future<void> theKeyboardIsStillUp(WidgetTester tester) async {
  expect(textFieldFocused, isTrue);
  expect(keyboardIsUp(tester), isTrue);
}
