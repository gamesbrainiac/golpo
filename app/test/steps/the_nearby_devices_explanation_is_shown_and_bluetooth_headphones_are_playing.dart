import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: the Nearby devices explanation is shown and Bluetooth headphones are playing
///
/// Without the permission the platform withholds the Bluetooth name and the
/// system cannot be told to move audio, so the fake port opens the system
/// switcher; once the prompt is accepted it names the headphones and moves
/// audio directly.
Future<void> theNearbyDevicesExplanationIsShownAndBluetoothHeadphonesArePlaying(
  WidgetTester tester,
) async {
  const unnamed = LocalOutput(
    id: 'airpods',
    route: OutputRoute(kind: OutputKind.bluetooth),
    isCurrent: true,
  );
  testPlayer.platform = OutputPlatform.android;
  testPlayer.nearby
    ..current = NearbyDevicesStatus.denied
    ..onGranted = () => testPlayer.localOutputs
      ..programmatic = true
      ..outputsNow = [
        phoneOutput(current: false),
        airPodsOutput(current: true),
      ];
  testPlayer.localOutputs
    ..programmatic = false
    ..outputsNow = [phoneOutput(current: false), unnamed];
  await openPlayOnPicker(tester);
  expect(find.byKey(playOnNearbyExplainKey), findsOneWidget);
}
