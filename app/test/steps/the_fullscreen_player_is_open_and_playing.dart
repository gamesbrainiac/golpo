import 'package:flutter_test/flutter_test.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the full-screen player is open and playing
Future<void> theFullscreenPlayerIsOpenAndPlaying(WidgetTester tester) async {
  await ensurePlayerOpen(tester);
  expect(testPlayer.backend.status.isSounding, isTrue);
}
