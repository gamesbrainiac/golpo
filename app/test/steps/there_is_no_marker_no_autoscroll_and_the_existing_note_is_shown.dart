import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/follow_indicator.dart';
import 'package:material_ui/material_ui.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: there is no marker, no auto-scroll and the existing note is shown
Future<void> thereIsNoMarkerNoAutoscrollAndTheExistingNoteIsShown(
  WidgetTester tester,
) async {
  final f = followScenario;
  expect(f.markerRect(tester), isNull);
  expect(f.scrollsSoFar, 0);
  expect(f.controller.location, f.marked);
  final note = find.byKey(followNoteKey);
  expect(note, findsOneWidget);
  expect(
    tester
        .widget<Text>(find.descendant(of: note, matching: find.byType(Text)))
        .data,
    'No matching text for this chapter',
  );
}
