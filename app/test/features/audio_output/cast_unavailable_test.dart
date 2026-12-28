@Tags(['audio-output'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/device_fixtures.dart';
import '../../support/play_on_harness.dart';
import '../../support/player_harness.dart';

/// Cast on a device without Google Play services (add-open-distribution
/// task 2.11): the platform channel answers `unavailable`.
void main() {
  void otherOutputs() {
    testPlayer.localOutputs.outputsNow = [
      phoneOutput(),
      airPodsOutput(),
      wiredOutput(),
    ];
  }

  testWidgets('the picker lists the other outputs and no Cast entry or error', (
    tester,
  ) async {
    otherOutputs();
    final calls = makeCastCannotBeInitialised();
    await openPlayOnPicker(tester);
    expect(calls, ['endLeftover', 'startDiscovery']);
    expectRow('This phone', OutputKind.phoneSpeaker, current: true);
    expectRow('AirPods', OutputKind.bluetooth, current: false);
    expectRow('Headphones', OutputKind.wiredHeadphones, current: false);
    expectNoCastEntriesOrErrors(tester);
    expect(find.byKey(playOnMessageKey), findsNothing);
  });

  testWidgets('other outputs still work', (tester) async {
    otherOutputs();
    makeCastCannotBeInitialised();
    await openPlayOnPicker(tester);
    await tester.tap(rowNamed('AirPods'));
    await tester.pumpAndSettle();
    expect(testPlayer.localOutputs.switches, ['airpods']);
    expectRow('AirPods', OutputKind.bluetooth, current: true);
    expectNoCastEntriesOrErrors(tester);
  });

  testWidgets('opening the picker again does not ask the platform again', (
    tester,
  ) async {
    otherOutputs();
    final calls = makeCastCannotBeInitialised();
    await openPlayOnPicker(tester);
    expect(calls, ['endLeftover', 'startDiscovery']);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Play on'), findsNothing);
    await openPlayOnPicker(tester);
    expect(calls, [
      'endLeftover',
      'startDiscovery',
    ], reason: 'unavailable is remembered');
    expectRow('This phone', OutputKind.phoneSpeaker, current: true);
  });

  testWidgets('rows keep their semantics labels', (tester) async {
    otherOutputs();
    makeCastCannotBeInitialised();
    final handle = tester.ensureSemantics();
    await openPlayOnPicker(tester);
    expect(
      tester.getSemantics(find.byKey(playOnCurrentKey)).label,
      'This phone, Phone, selected',
    );
    expect(
      tester.getSemantics(find.byKey(playOnRowKey('local:airpods'))).label,
      'AirPods, Bluetooth',
    );
    handle.dispose();
  });

  testWidgets('landscape at 200 percent text scrolls and stays usable', (
    tester,
  ) async {
    useDevice(tester, phone, landscape: true, textScale: 2);
    otherOutputs();
    makeCastCannotBeInitialised();
    await openPlayOnPicker(tester);
    await tester.ensureVisible(find.byKey(playOnVolumeKey));
    await tester.pumpAndSettle();
    expectNoCastEntriesOrErrors(tester);
    expect(find.byKey(playOnVolumeKey), findsOneWidget);
  });
}
