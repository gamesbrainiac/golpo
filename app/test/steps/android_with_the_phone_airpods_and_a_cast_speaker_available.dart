import 'package:flutter_test/flutter_test.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: Android with the phone, AirPods and a Cast speaker {'Kitchen'} available
Future<void> androidWithThePhoneAirpodsAndACastSpeakerAvailable(
  WidgetTester tester,
  String param1,
) async {
  testPlayer.localOutputs.outputsNow = [phoneOutput(), airPodsOutput()];
  testPlayer.cast.addDevice(kitchen);
}
