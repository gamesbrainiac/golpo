import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/settings/listening_text.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the explanation comes before Android's question, then the question about language data, and after a yes to each the switch is on
Future<void>
theExplanationComesBeforeAndroidsQuestionThenTheQuestionAboutLanguageDataAndAfterAYesToEachTheSwitchIsOn(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  final recogniser = tab.recogniser;
  expect(tab.message(tester), listeningExplanation);
  expect(recogniser.prepared, isEmpty, reason: 'Android asked nothing yet');
  await tab.tap(tester, listeningOfferYesKey);
  expect(recogniser.prepared, hasLength(1));
  expect(recogniser.microphoneAllowed, 1);
  expect(tab.message(tester), listeningDownloadQuestionAndroid('English'));
  recogniser.supportAfterPrepare = SpeechSupport.ready;
  await tab.tap(tester, languageDataYesKey);
  expect(recogniser.prepared, hasLength(2));
  expect(recogniser.microphoneAllowed, 1);
  expect(await tab.choice(tester), ListeningChoice.on);
  expect(tab.message(tester), isNull);
  expect(await tab.heard(tester, 1), hasLength(1));
}
