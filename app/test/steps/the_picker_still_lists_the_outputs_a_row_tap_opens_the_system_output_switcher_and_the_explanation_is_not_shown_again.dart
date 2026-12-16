import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: the picker still lists the outputs, a row tap opens the system output switcher and the explanation is not shown again
Future<void>
thePickerStillListsTheOutputsARowTapOpensTheSystemOutputSwitcherAndTheExplanationIsNotShownAgain(
  WidgetTester tester,
) async {
  expect(find.byKey(playOnNearbyExplainKey), findsNothing);
  expect(find.byKey(playOnNearbyLaterKey), findsOneWidget);
  expectRow('This phone', OutputKind.phoneSpeaker, current: true);
  expectRow('Bluetooth', OutputKind.bluetooth, current: false);
  await tester.tap(rowNamed('Bluetooth'));
  await tester.pumpAndSettle();
  expect(testPlayer.localOutputs.switches, ['airpods']);
  // The system output switcher took over: the sheet closes.
  expect(find.text('Play on'), findsNothing);
  expect(testPlayer.nearby.requests, 0);
}
