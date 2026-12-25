import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/player_ui_harness.dart';
import '../support/sleep_countdown_harness.dart';

/// Usage: the player opens paused at the stopped position
///
/// The full-screen player is up for the loaded book, nothing plays, and the
/// position is where the timer stopped it (not moved by the tap).
Future<void> thePlayerOpensPausedAtTheStoppedPosition(
  WidgetTester tester,
) async {
  expect(find.byKey(playerCoverKey), findsOneWidget);
  final engine = appContainer(tester).read(playbackEngineProvider).requireValue;
  expect(engine.state.isPlaying, isFalse);
  expect(engine.state.status, PlaybackStatus.paused);
  expect(engine.state.position, greaterThan(Duration.zero));
  expect(engine.state.position, stoppedPosition);
}
