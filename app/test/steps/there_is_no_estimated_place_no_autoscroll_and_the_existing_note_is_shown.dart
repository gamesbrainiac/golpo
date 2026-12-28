import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:golpo/features/player/text/chrome/passing_message.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: there is no estimated place, no auto-scroll and the existing note is shown
Future<void> thereIsNoEstimatedPlaceNoAutoscrollAndTheExistingNoteIsShown(
  WidgetTester tester,
) async {
  final f = followScenario;
  expect(f.markerBlock(tester), isNull);
  expect(f.scrollsSoFar, 0);
  expect(f.controller.location, f.marked);
  // Said and shown when the chapter began, and again on a long press.
  expect(f.rig.said, contains(kFollowNoMatchNote));
  await tester.longPress(find.byKey(followIndicatorKey));
  await tester.pump();
  final note = find.byKey(passingMessageKey);
  expect(note, findsOneWidget);
  expect(
    tester
        .widget<Text>(find.descendant(of: note, matching: find.byType(Text)))
        .data,
    'No matching text for this chapter',
  );
}
