import 'package:flutter_test/flutter_test.dart';

import '../support/estimate_a11y_harness.dart';

/// Usage: the estimate moves
Future<void> theEstimateMoves(WidgetTester tester) async {
  final s = estimateA11yOrNull;
  if (s == null) throw UnimplementedError('the estimate moves');
  await s.rig.tick(tester, 90, stepMs: 10000);
  expect(s.rig.estimatedBlock, isNot(s.labelledBefore));
}
