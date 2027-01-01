import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_catalog.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_question.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_text.dart';

import '../support/speech_data_ui_harness.dart';

/// Usage: Golpo names its size and its source and downloads nothing before the listener agrees
Future<void>
golpoNamesItsSizeAndItsSourceAndDownloadsNothingBeforeTheListenerAgrees(
  WidgetTester tester,
) async {
  final page = speechDataPage;
  final question = find.byKey(speechDataQuestionKey);
  final size = speechDataSize(page.rig.pack.downloadBytes);
  expect(
    find.descendant(
      of: question,
      matching: find.text('$size from Hugging Face'),
    ),
    findsOneWidget,
  );
  // What the listener reads for the real files.
  expect(
    speechDataQuestionWhat(speechDataPacks.single),
    '35 MB from Hugging Face',
  );
  await page.settle(tester);
  expect(page.rig.headers, isEmpty);
  expect(page.rig.onDisk, isEmpty);

  await page.tap(tester, find.byKey(speechDataYesKey));
  await page.until(tester, find.text(speechDataRemove));
  expect(page.rig.headers, isNotEmpty);
}
