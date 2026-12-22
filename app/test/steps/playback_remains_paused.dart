import 'package:flutter_test/flutter_test.dart';

import '../support/player_harness.dart';

/// Usage: playback remains paused
Future<void> playbackRemainsPaused(WidgetTester tester) async {
  expect(testPlayer.backend.status.isSounding, isFalse);
  expect(
    testPlayer.backend.calls
        .map((c) => c.toString())
        .where(
          (c) =>
              c.toLowerCase().contains('play') &&
              !c.toLowerCase().contains('pause'),
        ),
    isEmpty,
    reason: 'no play command reached the backend',
  );
}
