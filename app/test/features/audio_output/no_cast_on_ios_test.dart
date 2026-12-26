@Tags(['audio-output'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

import '../../support/play_on_harness.dart';
import '../../support/player_harness.dart';

/// There is no Cast on iOS (owner decision of 2026-12-26, add-playback task
/// 7.22). The decision is `OutputPlatform.offersCast`; these tests show it
/// holds in the picker even when a client reports a device.
void main() {
  void iosWithAReportingClient() {
    testPlayer
      ..platform = OutputPlatform.ios
      ..localOutputs.outputsNow = [
        phoneOutput(current: false),
        airPodsOutput(current: true),
      ];
    testPlayer.cast.addDevice(kitchen);
    // The one fake is both the row source and the discovery client.
    testPlayer.castDiscovery = testPlayer.cast;
  }

  testWidgets('the iOS picker shows no Cast row and starts no search', (
    tester,
  ) async {
    iosWithAReportingClient();
    await openPlayOnPicker(tester);
    expectRow('AirPods', OutputKind.bluetooth, current: true);
    expectRow('This phone', OutputKind.phoneSpeaker, current: false);
    expect(find.byKey(playOnSystemPickerKey), findsOneWidget);
    expect(playOnRow('remote:kitchen'), findsNothing);
    expectNoCastEntriesOrErrors(tester);
    expect(testPlayer.cast.discoveryStarts, 0);
    expect(testPlayer.cast.calls, isEmpty);
    expect(find.byKey(playOnNearbyExplainKey), findsNothing);
  });

  testWidgets('a device the client reports later is not listed either', (
    tester,
  ) async {
    iosWithAReportingClient();
    await openPlayOnPicker(tester);
    testPlayer.cast.addDevice(const FakeCastDevice(id: 'den', name: 'Den'));
    await tester.pumpAndSettle();
    expect(find.text('Den'), findsNothing);
    expect(find.text('Kitchen'), findsNothing);
    expect(testPlayer.cast.discoveryStarts, 0);
  });

  testWidgets('the same setup on Android does search and list the speaker', (
    tester,
  ) async {
    testPlayer.cast.addDevice(kitchen);
    testPlayer.castDiscovery = testPlayer.cast;
    await openPlayOnPicker(tester);
    expect(testPlayer.cast.discoveryStarts, 1);
    expectRow('Kitchen', OutputKind.cast, current: false);
  });
}
