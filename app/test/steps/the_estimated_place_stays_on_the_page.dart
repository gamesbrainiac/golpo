import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the estimated place stays on the page
Future<void> theEstimatedPlaceStaysOnThePage(WidgetTester tester) async {
  final f = followScenario;
  expect(f.markerBlock(tester), f.global(1, 1));
  expect(f.markedLengths, everyElement(inInclusiveRange(0.1, 0.75)));
  expectScrollsSpacedAtLeastTwoSeconds(f);
}
