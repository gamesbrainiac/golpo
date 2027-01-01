import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_question.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_status.dart';

import '../support/speech_data_ui_harness.dart';

/// Usage: the downloaded speech data is not the expected file
Future<void> theDownloadedSpeechDataIsNotTheExpectedFile(
  WidgetTester tester,
) async {
  final page = await speechDataUi(tester);
  // The right size, one wrong bit.
  final bytes = page.rig.servedWords.bytes;
  bytes[bytes.length ~/ 2] ^= 1;
  await page.tap(tester, find.byKey(speechDataButtonKey));
  await page.tap(tester, find.byKey(speechDataYesKey));
}
