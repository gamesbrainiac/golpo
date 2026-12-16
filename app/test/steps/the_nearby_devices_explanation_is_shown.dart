import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: the Nearby devices explanation is shown
Future<void> theNearbyDevicesExplanationIsShown(WidgetTester tester) async {
  testPlayer.platform = OutputPlatform.android;
  testPlayer.nearby.current = NearbyDevicesStatus.denied;
  testPlayer.localOutputs
    ..programmatic = false
    ..outputsNow = [phoneOutput(), airPodsOutput()];
  await openPlayOnPicker(tester);
  expect(find.byKey(playOnNearbyExplainKey), findsOneWidget);
}
