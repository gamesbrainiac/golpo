import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: {'Play on'} lists AirPods as current, {'This phone'}, {'Kitchen'} and a button that opens the system picker
Future<void> listsAirpodsAsCurrentAndAButtonThatOpensTheSystemPicker(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  expect(find.text(param1), findsOneWidget);
  expectRow('AirPods', OutputKind.bluetooth, current: true);
  expectRow(param2, OutputKind.phoneSpeaker, current: false);
  expectRow(param3, OutputKind.cast, current: false);
  expect(find.byKey(playOnSystemPickerKey), findsOneWidget);
  expect(find.text('AirPlay and Bluetooth'), findsOneWidget);
  await tester.tap(find.byKey(playOnSystemPickerKey));
  await tester.pumpAndSettle();
  expect(testPlayer.systemPickerOpens, 1);
}
