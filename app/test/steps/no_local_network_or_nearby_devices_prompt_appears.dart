import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';

import '../support/player_harness.dart';

/// Usage: no local network or nearby devices prompt appears
///
/// Nothing asked and nothing even read; iOS has no such string or entry at
/// all (`permissions_on_first_use_config_test.dart`).
Future<void> noLocalNetworkOrNearbyDevicesPromptAppears(
  WidgetTester tester,
) async {
  expect(testPlayer.nearby.requests, 0);
  expect(testPlayer.nearby.statusReads, 0);
  expect(find.byKey(playOnNearbyExplainKey), findsNothing);
  expect(find.text('Play on'), findsNothing);
}
