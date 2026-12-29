import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/settings/listening_text.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: Golpo asks once, and the system is asked only after a yes
Future<void> golpoAsksOnceAndTheSystemIsAskedOnlyAfterAYes(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(tab.message(tester), listeningOffer);
  expect(tab.recogniser.prepared, isEmpty);
  // Without an answer it does not come back.
  expect(await tab.choice(tester), ListeningChoice.off);
  await tab.tap(tester, listeningOfferYesKey);
  expect(tab.message(tester), listeningExplanation);
  expect(tab.recogniser.prepared, isEmpty);
  await tab.tap(tester, listeningOfferYesKey);
  expect(tab.recogniser.microphoneAllowed, 1);
  expect(await tab.choice(tester), ListeningChoice.on);
}
