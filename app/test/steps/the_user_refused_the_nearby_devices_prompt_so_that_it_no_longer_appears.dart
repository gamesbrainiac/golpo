import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: the user refused the Nearby devices prompt so that it no longer appears
Future<void> theUserRefusedTheNearbyDevicesPromptSoThatItNoLongerAppears(
  WidgetTester tester,
) async {
  testPlayer.platform = OutputPlatform.android;
  testPlayer.nearby.current = NearbyDevicesStatus.deniedForGood;
  testPlayer.localOutputs
    ..programmatic = false
    ..outputsNow = [phoneOutput(), airPodsOutput()];
}
