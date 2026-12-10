import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: playback stops and the mini player is hidden
///
/// The engine has no book, the backend is silent and released, and the
/// mini player is gone.
Future<void> playbackStopsAndTheMiniPlayerIsHidden(WidgetTester tester) async {
  expect(appEngine(tester).state, PlaybackState.initial);
  expect(testPlayer.backend.status.isSounding, isFalse);
  expect(testPlayer.backend.sources, isEmpty);
  expect(find.byKey(miniPlayerKey), findsNothing);
}
