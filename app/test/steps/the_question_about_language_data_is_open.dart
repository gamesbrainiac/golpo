import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_section.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_harness.dart';

/// Usage: the question about language data is open
Future<void> theQuestionAboutLanguageDataIsOpen(WidgetTester tester) async {
  testRecogniser
    ..supportNow = SpeechSupport.needsDownload
    ..supportAfterPrepare = SpeechSupport.needsDownload;
  await openListeningSettings(tester);
  await tapListeningSwitch(tester);
  expect(find.byKey(listeningDownloadNoKey), findsOneWidget);
}
