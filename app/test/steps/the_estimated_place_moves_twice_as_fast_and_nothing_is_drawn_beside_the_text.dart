import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the estimated place moves twice as fast and nothing is drawn beside the text
Future<void> theEstimatedPlaceMovesTwiceAsFastAndNothingIsDrawnBesideTheText(
  WidgetTester tester,
) async {
  final [start, once, twice] = followScenario.markedLengths;
  expect((twice - once) / (once - start), closeTo(2, 0.2));
  expectNothingBesideText(tester);
}
