import 'package:flutter_test/flutter_test.dart';

import '../support/estimate_a11y_harness.dart';

/// Usage: a screen reader is focused on the Text tab and the audio advances
Future<void> aScreenReaderIsFocusedOnTheTextTabAndTheAudioAdvances(
  WidgetTester tester,
) async {
  final s = await openEstimateA11y(tester);
  await s.rig.tick(tester, 2);
  s.labelledBefore = labelledBlock(tester);
  s.offsetBefore = s.rig.offset(tester);
  s.saidBefore = s.rig.rig.said.length;
  expect(s.labelledBefore, isNotNull);
}
