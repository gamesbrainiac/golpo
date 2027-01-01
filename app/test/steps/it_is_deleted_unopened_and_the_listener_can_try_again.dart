import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_state.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_text.dart';

import '../support/speech_data_ui_harness.dart';

/// Usage: it is deleted unopened and the listener can try again
Future<void> itIsDeletedUnopenedAndTheListenerCanTryAgain(
  WidgetTester tester,
) async {
  final page = speechDataPage;
  await page.until(tester, find.text(speechDataTryAgain));
  expect(
    find.text(speechDataFailureText(SpeechDataFailure.changed, page.rig.pack)),
    findsOneWidget,
  );
  expect(page.rig.onDisk, isEmpty);

  page.rig.serve();
  await page.tap(tester, find.text(speechDataTryAgain));
  await page.until(tester, find.text(speechDataRemove));
  expect(page.data.state, isA<SpeechDataReady>());
}
