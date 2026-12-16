import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: Android with Nearby devices not allowed and the picker never opened before
Future<void> androidWithNearbyDevicesNotAllowedAndThePickerNeverOpenedBefore(
  WidgetTester tester,
) async {
  testPlayer.platform = OutputPlatform.android;
  testPlayer.nearby.current = NearbyDevicesStatus.denied;
  testPlayer.localOutputs.outputsNow = [phoneOutput(), airPodsOutput()];
}
