import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';
import '../support/text_panel_checks.dart';

/// Usage: the audio advances past the last line above the panel
Future<void> theAudioAdvancesPastTheLastLineAboveThePanel(
  WidgetTester tester,
) async {
  final f = followScenario;
  // Where the paragraph that is under the panel now starts to be read.
  var block = f.estimatedBlock;
  while (f.textRect(tester, f.global(1, block)).bottom < coveredTop(tester)) {
    block++;
  }
  final scrolls = f.scrollsSoFar;
  while (f.estimatedBlock <= block) {
    await f.tick(tester, 1, stepMs: 10000);
    textPanelScenario.followedBottoms.add(
      f.textRect(tester, f.markerBlock(tester)!).bottom,
    );
  }
  expect(f.scrollsSoFar, greaterThan(scrolls), reason: 'the text followed');
}
