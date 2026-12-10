import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: playback pauses and the full-screen player does not open
Future<void> playbackPausesAndTheFullscreenPlayerDoesNotOpen(
  WidgetTester tester,
) async {
  expect(testPlayer.backend.status.playing, isFalse);
  expect(find.byKey(playerCoverKey), findsNothing);
  expect(byTooltipMessage('Play'), findsOneWidget);
}
