import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: skip back is {15} seconds and skip forward is {30} seconds
Future<void> skipBackIsSecondsAndSkipForwardIsSeconds(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  playerScenario
    ..skipBack = Duration(seconds: param1.toInt())
    ..skipForward = Duration(seconds: param2.toInt());
}
