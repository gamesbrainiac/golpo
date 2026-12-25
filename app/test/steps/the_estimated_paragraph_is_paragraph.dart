import 'package:flutter_test/flutter_test.dart';

import '../support/estimate_a11y_harness.dart';

/// Usage: the estimated paragraph is paragraph {35}
Future<void> theEstimatedParagraphIsParagraph(
  WidgetTester tester,
  num param1,
) async {
  // One paragraph a minute: half a minute into the one after it.
  final s = await openEstimateA11y(
    tester,
    positionMs: ((param1.toInt() + 0.5) * 60000).round(),
  );
  await s.rig.tick(tester, 3);
  expect(s.rig.estimatedBlock, param1);
  expect(labelledBlock(tester), param1);
}
