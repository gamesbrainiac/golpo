import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: phone, wired and Bluetooth outputs work and a row explains how to allow Cast devices in settings
///
/// The line is about Nearby devices, which gates the search for Cast
/// speakers; its button opens the system settings.
Future<void>
phoneWiredAndBluetoothOutputsWorkAndARowExplainsHowToAllowCastDevicesInSettings(
  WidgetTester tester,
) async {
  expect(find.byKey(playOnNearbySettingsKey), findsOneWidget);
  expect(find.text('Open settings'), findsOneWidget);
  expect(find.byKey(playOnNearbyExplainKey), findsNothing);
  expect(testPlayer.nearby.requests, 0);
  expectRow('This phone', OutputKind.phoneSpeaker, current: true);
  expectRow(
    OutputKind.wiredHeadphones.displayName,
    OutputKind.wiredHeadphones,
    current: false,
  );
  expectRow('Bluetooth', OutputKind.bluetooth, current: false);
  // Each of them takes the sound when tapped.
  for (final (name, id) in [
    ('Bluetooth', 'airpods'),
    (OutputKind.wiredHeadphones.displayName, 'wired'),
    ('This phone', 'phone'),
  ]) {
    await tester.tap(rowNamed(name));
    await tester.pumpAndSettle();
    expect(testPlayer.localOutputs.switches.last, id);
  }
  expect(testPlayer.localOutputs.switches, ['airpods', 'wired', 'phone']);
}
