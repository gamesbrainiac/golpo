import 'package:flutter_test/flutter_test.dart';

import '../support/ahead_harness.dart';
import '../support/ai_server_harness.dart' show homeAddress;

/// Usage: the switch is on, the device charges and the server has an http address in the home network
Future<void>
theSwitchIsOnTheDeviceChargesAndTheServerHasAnHttpAddressInTheHomeNetwork(
  WidgetTester tester,
) async {
  await openAheadPlayer(tester, FakeQuietWork(), address: homeAddress);
  await turnAhead(tester, on: true);
  await passAheadInterval(tester);
}
