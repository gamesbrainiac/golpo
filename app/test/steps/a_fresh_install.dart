import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: a fresh install
///
/// Android, where the Nearby devices permission has never been asked for.
Future<void> aFreshInstall(WidgetTester tester) async {
  testPlayer.platform = OutputPlatform.android;
  testPlayer.nearby.current = NearbyDevicesStatus.denied;
  testPlayer.localOutputs.outputsNow = [phoneOutput(), airPodsOutput()];
}
