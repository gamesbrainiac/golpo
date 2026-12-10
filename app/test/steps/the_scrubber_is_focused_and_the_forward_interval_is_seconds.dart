import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';
import 'the_scrubber_is_focused.dart';

/// Usage: the scrubber is focused and the forward interval is {30} seconds
Future<void> theScrubberIsFocusedAndTheForwardIntervalIsSeconds(
  WidgetTester tester,
  num param1,
) async {
  playerScenario.skipForward = Duration(seconds: param1.toInt());
  await theScrubberIsFocused(tester);
}
