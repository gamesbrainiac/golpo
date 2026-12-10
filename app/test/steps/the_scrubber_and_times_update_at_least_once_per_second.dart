import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: the scrubber and times update at least once per second
Future<void> theScrubberAndTimesUpdateAtLeastOncePerSecond(
  WidgetTester tester,
) async {
  final seen = playerScenario.timesSeen;
  expect(seen, hasLength(4));
  expect(seen.map((t) => t.$1), ['0:00', '0:01', '0:02', '0:03']);
  for (var i = 1; i < seen.length; i++) {
    expect(seen[i].$2, isNot(seen[i - 1].$2), reason: 'chapter remaining');
    expect(seen[i].$3, isNot(seen[i - 1].$3), reason: 'left in book');
  }
}
