import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: the Bluetooth device is listed by name and the sound moves to the phone speaker without opening the system switcher
Future<void>
theBluetoothDeviceIsListedByNameAndTheSoundMovesToThePhoneSpeakerWithoutOpeningTheSystemSwitcher(
  WidgetTester tester,
) async {
  expectRow('AirPods', OutputKind.bluetooth, current: false);
  expectRow('This phone', OutputKind.phoneSpeaker, current: true);
  expect(testPlayer.localOutputs.switches, ['phone']);
  // The sheet is still open: the system switcher did not take over.
  expect(find.text('Play on'), findsOneWidget);
}
