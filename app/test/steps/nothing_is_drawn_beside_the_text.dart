import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: nothing is drawn beside the text
Future<void> nothingIsDrawnBesideTheText(WidgetTester tester) async {
  expectNothingBesideText(tester);
}
