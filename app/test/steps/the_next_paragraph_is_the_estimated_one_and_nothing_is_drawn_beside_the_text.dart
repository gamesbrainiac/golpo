import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the next paragraph is the estimated one and nothing is drawn beside the text
Future<void> theNextParagraphIsTheEstimatedOneAndNothingIsDrawnBesideTheText(
  WidgetTester tester,
) async {
  final f = followScenario;
  expect(f.markerBlock(tester), f.markedBlock! + 1);
  expectNothingBesideText(tester);
}
