import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the bar grows twice as fast
Future<void> theBarGrowsTwiceAsFast(WidgetTester tester) async {
  final [start, once, twice] = followScenario.markedLengths;
  expect((twice - once) / (once - start), closeTo(2, 0.2));
}
