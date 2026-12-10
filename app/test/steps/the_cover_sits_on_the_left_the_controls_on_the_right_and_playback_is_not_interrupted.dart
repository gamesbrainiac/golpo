import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the cover sits on the left, the controls on the right and playback is not interrupted
Future<void>
theCoverSitsOnTheLeftTheControlsOnTheRightAndPlaybackIsNotInterrupted(
  WidgetTester tester,
) async {
  expectCoverLeftControlsRight(tester);
  final before = playerScenario.beforeRotation!;
  expect(
    tester.element(find.byType(FullScreenPlayer)),
    same(before.playerElement),
    reason: 'the player was not rebuilt as a new route',
  );
  expect(testPlayer.backend.status.isSounding, isTrue);
  expect(testPlayer.backend.position, before.position);
  expect(testPlayer.backend.calls, before.calls, reason: 'no engine command');
}
