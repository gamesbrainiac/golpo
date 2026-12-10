import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_scrubber.dart';

import '../support/player_ui_harness.dart';

/// Usage: the user drags the scrubber
///
/// Puts a finger down a quarter of the way along the bar and drags it to the
/// middle (the middle of the 30 minute chapter, 15:00), without lifting it.
/// Leaves the gesture in the scenario for the Then step.
Future<void> theUserDragsTheScrubber(WidgetTester tester) async {
  await ensurePlayerOpen(tester);
  final rect = tester.getRect(find.byKey(playerScrubberKey));
  const inset = 8.0;
  final track = rect.width - 2 * inset;
  final y = rect.center.dy;
  final gesture = await tester.startGesture(
    Offset(rect.left + inset + track * 0.25, y),
    kind: PointerDeviceKind.touch,
  );
  playerScenario.scrubDrag = gesture;
  await gesture.moveTo(Offset(rect.left + inset + track * 0.4, y));
  await gesture.moveTo(Offset(rect.left + inset + track * 0.5, y));
  await tester.pump();
}
