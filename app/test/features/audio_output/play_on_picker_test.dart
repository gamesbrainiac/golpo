// The goldens are regenerated from the `app/` directory with:
//   fvm flutter test --update-goldens --tags golden \
//     test/features/audio_output/play_on_picker_test.dart
@Tags(['audio-output'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/play_on_harness.dart';
import '../../support/player_harness.dart';
import '../../theme/font_loader.dart';

void main() {
  setUpAll(loadGolpoFonts);

  void twoDevices() {
    testPlayer.localOutputs.outputsNow = [
      phoneOutput(),
      airPodsOutput(),
      wiredOutput(),
    ];
    testPlayer.cast.addDevice(kitchen);
  }

  testWidgets('choosing AirPods moves audio and marks the row current', (
    tester,
  ) async {
    twoDevices();
    await openPlayOnPicker(tester);
    await tester.tap(rowNamed('AirPods'));
    await tester.pumpAndSettle();
    expect(testPlayer.localOutputs.switches, ['airpods']);
    expectRow('AirPods', OutputKind.bluetooth, current: true);
    expectRow('This phone', OutputKind.phoneSpeaker, current: false);
    expect(find.byKey(playOnMessageKey), findsNothing);
  });

  testWidgets('choosing This phone from Bluetooth moves back', (tester) async {
    testPlayer.localOutputs.outputsNow = [
      phoneOutput(current: false),
      airPodsOutput(current: true),
    ];
    await openPlayOnPicker(tester);
    await tester.tap(rowNamed('This phone'));
    await tester.pumpAndSettle();
    expect(testPlayer.localOutputs.switches, ['phone']);
    expectRow('This phone', OutputKind.phoneSpeaker, current: true);
  });

  testWidgets('a failed switch says so and keeps the current row', (
    tester,
  ) async {
    twoDevices();
    await openPlayOnPicker(tester);
    // The AirPods go away while the list still shows them.
    testPlayer.localOutputs.refuse = true;
    await tester.tap(rowNamed('AirPods'));
    await tester.pumpAndSettle();
    expect(find.byKey(playOnMessageKey), findsOneWidget);
    expect(find.textContaining("Couldn't switch to AirPods"), findsOneWidget);
    expect(find.byKey(playOnFailureKey), findsNothing);
    expectRow('This phone', OutputKind.phoneSpeaker, current: true);
    expect(find.text('Play on'), findsOneWidget);
  });

  testWidgets('the system switcher opening closes the sheet', (tester) async {
    twoDevices();
    testPlayer.localOutputs.programmatic = false;
    await openPlayOnPicker(tester);
    await tester.tap(rowNamed('AirPods'));
    await tester.pumpAndSettle();
    expect(find.text('Play on'), findsNothing);
  });

  testWidgets('rows are 44 points tall and read as name, kind, current', (
    tester,
  ) async {
    twoDevices();
    final handle = tester.ensureSemantics();
    await openPlayOnPicker(tester);
    for (final name in ['This phone', 'AirPods', 'Headphones', 'Kitchen']) {
      expect(
        tester.getSize(rowNamed(name)).height,
        greaterThanOrEqualTo(44),
        reason: name,
      );
    }
    expect(
      tester.getSemantics(find.byKey(playOnCurrentKey)).label,
      'This phone, Phone, selected',
    );
    expect(
      tester.getSemantics(find.byKey(playOnRowKey('local:airpods'))).label,
      'AirPods, Bluetooth',
    );
    expect(
      tester.getSemantics(find.byKey(playOnRowKey('local:wired'))).label,
      'Headphones',
    );
    handle.dispose();
  });

  testWidgets('landscape at 200 percent text scrolls and stays usable', (
    tester,
  ) async {
    useDevice(tester, phone, landscape: true, textScale: 2);
    twoDevices();
    await openPlayOnPicker(tester);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(playOnVolumeKey));
    await tester.ensureVisible(rowNamed('Kitchen'));
    await tester.pumpAndSettle();
    expect(find.byKey(playOnVolumeKey), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the volume slider follows the system volume', (tester) async {
    testPlayer.volume.volume = 0.6;
    await openPlayOnPicker(tester);
    final slider = tester.widget<Slider>(find.byKey(playOnVolumeKey));
    expect(slider.value, closeTo(0.6, 0.001));
  });

  testWidgets('without a system volume the picker points to the buttons', (
    tester,
  ) async {
    testPlayer.volume.volume = null;
    await openPlayOnPicker(tester);
    expect(find.byKey(playOnVolumeKey), findsNothing);
    expect(find.textContaining('volume buttons'), findsOneWidget);
  });

  testWidgets('without a system picker the iOS button says where to look', (
    tester,
  ) async {
    testPlayer.platform = OutputPlatform.ios;
    await openPlayOnPicker(tester);
    await tester.tap(find.byKey(playOnSystemPickerKey));
    await tester.pumpAndSettle();
    expect(find.textContaining('Control Centre'), findsOneWidget);
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets('Play on sheet, ${brightness.name}', tags: ['golden'], (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      testPlayer.localOutputs.outputsNow = [
        phoneOutput(current: false),
        airPodsOutput(current: true),
        wiredOutput(),
      ];
      testPlayer.cast.addDevice(kitchen);
      await openPlayOnPicker(tester);
      await expectLater(
        find.byType(BottomSheet),
        matchesGoldenFile('goldens/play_on_sheet_${brightness.name}.png'),
      );
    });
  }
}
