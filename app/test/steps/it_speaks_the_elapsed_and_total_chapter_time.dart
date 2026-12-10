import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_scrubber.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: it speaks the elapsed and total chapter time
///
/// "Position", then the elapsed time (the book has just started) of the 30
/// minute chapter, in words.
Future<void> itSpeaksTheElapsedAndTotalChapterTime(WidgetTester tester) async {
  final node = nodeOf(tester, playerScrubberKey);
  expect(node.label, 'Position');
  expect(
    node.value,
    spokenPosition(testPlayer.backend.position, const Duration(minutes: 30)),
  );
  expect(node.value, '0 seconds of 30 minutes');
  releaseScreenReader();
}
