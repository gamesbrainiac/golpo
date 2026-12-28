import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/reader/reader_marker.dart';

import '../support/estimate_a11y_harness.dart';

/// Usage: focus does not move and the {'Estimated position'} toggle action moves focus to the estimated paragraph
///
/// The audio moved the estimate without an announcement, a scroll or a focus
/// change; only the toggle's own action ("Go to the estimated position",
/// task TXT-324) brings the estimated paragraph back to the screen, and it
/// says its own new state (an announcement the user asked for). (The code never moves the screen reader's focus
/// itself: see the task's report.)
Future<void>
focusDoesNotMoveAndTheToggleActionMovesFocusToTheEstimatedParagraph(
  WidgetTester tester,
  String param1,
) async {
  final s = estimateA11y;
  final f = s.rig;
  expect(f.rig.said, hasLength(s.saidBefore!), reason: 'nothing announced');
  expect(labelledBlock(tester), f.estimatedBlock, reason: 'label moved');
  // The user reads elsewhere; the toggle's action takes them back.
  await f.userDrag(tester, dy: 3000);
  expect(f.markerBlock(tester), isNull, reason: 'estimate off screen');
  final toggle = toggleNode(tester);
  expect(toggle.getSemanticsData().label, startsWith(param1));
  performCustomAction(toggle, followGoToEstimateLabel);
  await f.settle(tester);
  await f.tick(tester, 3);
  expect(f.markerBlock(tester), isNotNull, reason: 'estimate on screen');
  expect(labelledBlock(tester), f.estimatedBlock);
  expect(
    markerNodes(tester).single.getSemanticsData().label,
    contains(readerMarkerLabel),
  );
  expect(
    semanticsNodes(tester).any(
      (n) => n.getSemanticsData().flagsCollection.isFocused == Tristate.isTrue,
    ),
    isFalse,
  );
  releaseEstimateA11y();
}
