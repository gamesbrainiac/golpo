import 'package:flutter_test/flutter_test.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the position moves {30} seconds forward
Future<void> thePositionMovesSecondsForward(
  WidgetTester tester,
  num param1,
) async {
  expect(
    testPlayer.backend.position,
    playerScenario.positionBefore! + Duration(seconds: param1.toInt()),
  );
  releaseScreenReader();
}
