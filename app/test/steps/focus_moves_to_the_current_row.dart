import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: focus moves to the current row
///
/// AirPods Pro are the current output; the screen reader focuses their row.
Future<void> focusMovesToTheCurrentRow(WidgetTester tester) async {
  testPlayer.localOutputs.outputsNow = [
    phoneOutput(current: false),
    bluetoothOutput('airpods-pro', 'AirPods Pro', current: true),
  ];
  await openPlayOnPicker(tester);
  playerScenario.focusedNode = nodeOf(tester, playOnCurrentKey);
}
