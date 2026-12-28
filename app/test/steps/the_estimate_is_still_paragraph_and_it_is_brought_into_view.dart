import 'package:flutter_test/flutter_test.dart';

import '../support/estimate_a11y_harness.dart';

/// Usage: the estimate is still paragraph {35} and it is brought into view
Future<void> theEstimateIsStillParagraphAndItIsBroughtIntoView(
  WidgetTester tester,
  num param1,
) async {
  final s = estimateA11y;
  expect(tester.takeException(), isNull);
  expect(s.rig.estimatedBlock, param1);
  expect(labelledBlock(tester), param1);
  expect(s.rig.markerBlock(tester), isNotNull, reason: 'in view');
  releaseEstimateA11y();
}
