import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_scrubber.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the times show the drag target and playback seeks on release
Future<void> theTimesShowTheDragTargetAndPlaybackSeeksOnRelease(
  WidgetTester tester,
) async {
  String text(Key key) => tester.widget<Text>(find.byKey(key)).data!;
  final gesture = playerScenario.scrubDrag!;
  final backend = testPlayer.backend;

  // While the finger is down: the middle of the chapter is previewed in all
  // three times and the engine has not moved.
  expect(text(playerElapsedKey), '15:00');
  expect(text(playerChapterRemainingKey), '-15:00');
  expect(text(playerBookRemainingKey), '45:00 left in book');
  expect(backend.position, Duration.zero);

  // Audio advancing during the drag does not move the preview.
  testPlayer.clock.advance(const Duration(seconds: 5));
  await settlePlayer(tester);
  expect(text(playerElapsedKey), '15:00');

  // On release: one seek to the target, and the times stay there.
  await gesture.up();
  playerScenario.scrubDrag = null;
  await settlePlayer(tester);
  expect(backend.position, const Duration(minutes: 15));
  expect(text(playerElapsedKey), '15:00');
  expect(text(playerBookRemainingKey), '45:00 left in book');
}
