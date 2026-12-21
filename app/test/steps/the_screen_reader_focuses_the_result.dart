import 'package:flutter_test/flutter_test.dart';

import '../support/search_a11y_harness.dart';
import '../support/search_harness.dart';

/// Usage: the screen reader focuses the result {'Dracula'}
Future<void> theScreenReaderFocusesTheResult(
  WidgetTester tester,
  String param1,
) async {
  focusOn(tester, searchRowFinder(param1));
}
