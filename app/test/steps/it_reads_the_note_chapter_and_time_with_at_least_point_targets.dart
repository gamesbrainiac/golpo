import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: it reads the note, chapter and time, with at least {44} point targets
///
/// The focused row is one node that reads "Great quote, Opening, at 12
/// minutes 30 seconds", offers a tap and is at least [param1] points high and
/// wide.
Future<void> itReadsTheNoteChapterAndTimeWithAtLeastPointTargets(
  WidgetTester tester,
  num param1,
) async {
  final node = playerScenario.focusedNode!;
  final data = node.getSemanticsData();
  expect(data.label, 'Great quote, Opening, at 12 minutes 30 seconds');
  expect(data.hasAction(SemanticsAction.tap), isTrue);
  expect(node.rect.height, greaterThanOrEqualTo(param1));
  expect(node.rect.width, greaterThanOrEqualTo(param1));
  releaseScreenReader();
}
