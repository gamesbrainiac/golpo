import 'package:flutter_test/flutter_test.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: Cast cannot be initialised
Future<void> castCannotBeInitialised(WidgetTester tester) async {
  // The other outputs the picker should still list.
  testPlayer.localOutputs.outputsNow = [phoneOutput(), airPodsOutput()];
  makeCastCannotBeInitialised();
}
