import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: one recognition runs for the current position and playback goes on as before
Future<void> oneRecognitionRunsForTheCurrentPositionAndPlaybackGoesOnAsBefore(
  WidgetTester tester,
) async {
  expectOneRecognitionHere();
  final follow = listeningTab.follow;
  expect(follow.playing, isTrue);
  expect(follow.positionMs, listeningPositionMs);
  expect(follow.engine.chapterSeeks, isEmpty);
  expect(follow.paragraphPort.seeks, isEmpty);
}
