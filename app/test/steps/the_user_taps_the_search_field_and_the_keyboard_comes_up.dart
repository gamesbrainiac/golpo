import 'package:flutter_test/flutter_test.dart';

import '../support/keyboard_harness.dart';

/// Usage: the user taps the search field and the keyboard comes up
Future<void> theUserTapsTheSearchFieldAndTheKeyboardComesUp(
  WidgetTester tester,
) => tapSearchField(tester);
