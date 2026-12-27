import 'package:flutter_test/flutter_test.dart';

import '../support/keyboard_harness.dart';

/// Usage: the keyboard is closed and the navigation bar is shown
Future<void> theKeyboardIsClosedAndTheNavigationBarIsShown(
  WidgetTester tester,
) async => expectKeyboardLeft(tester);
