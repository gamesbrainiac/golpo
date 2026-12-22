import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: it reads one sentence with units spelled out
Future<void> itReadsOneSentenceWithUnitsSpelledOut(WidgetTester tester) async {
  final label = playerScenario.focusedNode!.getSemanticsData().label;
  expect(
    label,
    matches(RegExp(r'^[^.]+ in progress, [^.]+ downloaded, [^.]+ free$')),
  );
  expect(label, isNot(matches(RegExp(r'\b(B|KB|MB|GB)\b'))));
  releaseScreenReader();
}
