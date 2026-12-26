import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: Golpo lists no Cast row, starts no search for Cast devices and asks for no local network access
Future<void>
golpoListsNoCastRowStartsNoSearchForCastDevicesAndAsksForNoLocalNetworkAccess(
  WidgetTester tester,
) async {
  expect(playOnRow('remote:kitchen'), findsNothing);
  expectNoCastEntriesOrErrors(tester);
  expect(testPlayer.cast.discoveryStarts, 0, reason: 'no Cast search');
  expect(testPlayer.cast.calls, isEmpty, reason: 'no call to the Cast client');
  // The only local network prompt there could be is the Nearby devices
  // explanation (Android only): the iOS picker shows none.
  expect(find.byKey(playOnNearbyExplainKey), findsNothing);
  expect(find.byKey(playOnNearbyLaterKey), findsNothing);
  expect(find.byKey(playOnNearbySettingsKey), findsNothing);
  expect(testPlayer.platform, OutputPlatform.ios);
}
