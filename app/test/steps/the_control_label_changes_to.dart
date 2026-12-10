import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the control label changes to {'Pause'}
///
/// The play control's label, and the audio itself, after activating it.
Future<void> theControlLabelChangesTo(
  WidgetTester tester,
  String param1,
) async {
  expect(nodeOf(tester, playerPlayPauseKey).label, param1);
  expect(testPlayer.backend.status.isSounding, param1 == 'Pause');
  releaseScreenReader();
}
