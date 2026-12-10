import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/device_fixtures.dart';
import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the full-screen player is open in portrait
///
/// A phone held upright with a book playing; what the rotation must keep is
/// noted for the step that checks it.
Future<void> theFullscreenPlayerIsOpenInPortrait(WidgetTester tester) async {
  device.landscape = false;
  await ensurePlayerOpen(tester);
  expect(testPlayer.backend.status.isSounding, isTrue);
  playerScenario.beforeRotation = PlayerSnapshot(
    calls: List.of(testPlayer.backend.calls),
    position: testPlayer.backend.position,
    playerElement: tester.element(find.byType(FullScreenPlayer)),
  );
}
