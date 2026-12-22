import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_scrubber.dart';

/// Usage: the scrubber, transport and control row stay visible
Future<void> theScrubberTransportAndControlRowStayVisible(
  WidgetTester tester,
) async {
  expect(find.byKey(playerScrubberKey), findsOneWidget);
  for (final key in [
    playerPreviousChapterKey,
    playerSkipBackKey,
    playerPlayPauseKey,
    playerSkipForwardKey,
    playerNextChapterKey,
    playerSpeedKey,
    playerSleepTimerKey,
    playerBookmarksKey,
    playerOutputKey,
  ]) {
    expect(find.byKey(key), findsOneWidget, reason: '$key');
  }
}
