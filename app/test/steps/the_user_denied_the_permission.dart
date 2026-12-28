import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: the user denied the permission
///
/// Refused so that the system prompt no longer appears.
Future<void> theUserDeniedThePermission(WidgetTester tester) async {
  testPlayer.platform = OutputPlatform.android;
  testPlayer.nearby.current = NearbyDevicesStatus.deniedForGood;
  testPlayer.localOutputs.outputsNow = [
    phoneOutput(),
    wiredOutput(),
    airPodsOutput(),
  ];
}
