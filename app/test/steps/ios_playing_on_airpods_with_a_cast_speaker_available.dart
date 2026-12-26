import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: iOS playing on AirPods with a Cast speaker {'Kitchen'} available
Future<void> iosPlayingOnAirpodsWithACastSpeakerAvailable(
  WidgetTester tester,
  String param1,
) async {
  testPlayer.platform = OutputPlatform.ios;
  testPlayer.localOutputs.outputsNow = [
    phoneOutput(current: false),
    airPodsOutput(current: true),
  ];
  testPlayer.cast.addDevice(kitchen);
  testPlayer.castDiscovery = testPlayer.cast;
}
