import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo/features/settings/listening_text.dart';

import '../support/listening_tab_harness.dart';

/// Usage: Golpo asks in one sentence that says what it does and that the audio stays on this device, and nothing listens before the answer
Future<void>
golpoAsksInOneSentenceThatSaysWhatItDoesAndThatTheAudioStaysOnThisDeviceAndNothingListensBeforeTheAnswer(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(tab.message(tester), listeningOffer);
  expect(listeningOffer, contains('find your place in the text'));
  expect(listeningOffer, contains('the audio stays on this device'));
  expect('.'.allMatches(listeningOffer), hasLength(1));
  expect(find.byKey(listeningOfferYesKey), findsOneWidget);
  expect(find.byKey(listeningOfferNoKey), findsOneWidget);
  expect(tab.follow.rig.said.where((s) => s == listeningOffer), hasLength(1));
  await tab.pause(tester);
  await tab.play(tester);
  expect(tab.message(tester), listeningOffer);
  expect(tab.recogniser.requests, isEmpty);
  expect(tab.recogniser.prepared, isEmpty);
}
