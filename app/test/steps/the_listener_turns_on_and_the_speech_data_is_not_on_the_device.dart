import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_state.dart';
import 'package:material_ui/material_ui.dart';

import '../support/speech_data_ui_harness.dart';

/// Usage: the listener turns on {'Follow the audio'} and the speech data is not on the device
Future<void> theListenerTurnsOnAndTheSpeechDataIsNotOnTheDevice(
  WidgetTester tester,
  String param1,
) async {
  final page = await speechDataUi(tester);
  expect(page.data.state, isA<SpeechDataMissing>());
  await page.tap(tester, find.widgetWithText(SwitchListTile, param1));
}
