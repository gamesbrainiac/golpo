import 'package:flutter_test/flutter_test.dart';

import '../support/estimate_a11y_harness.dart';

/// Usage: system text size changes to {200} percent
Future<void> systemTextSizeChangesToPercent(
  WidgetTester tester,
  num param1,
) async {
  final s = estimateA11yOrNull;
  if (s == null) {
    throw UnimplementedError('system text size changes to $param1 percent');
  }
  s.rig.rig.textScaleNotifier.value = param1 / 100;
  await s.rig.settle(tester);
  await s.rig.tick(tester, 3);
}
