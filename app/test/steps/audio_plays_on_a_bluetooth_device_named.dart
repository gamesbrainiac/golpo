import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/player_harness.dart';

/// Usage: audio plays on a Bluetooth device named {'AirPods Pro'}
Future<void> audioPlaysOnABluetoothDeviceNamed(
  WidgetTester tester,
  String name,
) async {
  testPlayer.routes.route = OutputRoute(kind: OutputKind.bluetooth, name: name);
}
