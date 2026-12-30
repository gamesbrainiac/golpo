import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/settings/listening_text.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener answers Golpo's question with yes
Future<void> theListenerAnswersGolposQuestionWithYes(
  WidgetTester tester,
) async {
  expect(listeningTab.message(tester), listeningOffer);
  await listeningTab.tap(tester, listeningOfferYesKey);
}
