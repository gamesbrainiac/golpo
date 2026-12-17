import 'package:flutter_test/flutter_test.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the player is in landscape
Future<void> thePlayerIsInLandscape(WidgetTester tester) async {
  holdPhoneInLandscape(tester);
  await ensurePlayerOpen(tester);
  await tester.pumpAndSettle();
  expect(testPlayer.backend.status.isSounding, isTrue);
}
