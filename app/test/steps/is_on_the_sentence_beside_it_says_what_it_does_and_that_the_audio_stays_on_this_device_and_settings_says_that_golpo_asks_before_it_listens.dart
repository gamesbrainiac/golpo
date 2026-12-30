import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_text.dart';

import '../support/listening_harness.dart';

/// Usage: {'Find the place by listening'} is on, the sentence beside it says what it does and that the audio stays on this device, and Settings says that Golpo asks before it listens
Future<void>
isOnTheSentenceBesideItSaysWhatItDoesAndThatTheAudioStaysOnThisDeviceAndSettingsSaysThatGolpoAsksBeforeItListens(
  WidgetTester tester,
  String param1,
) async {
  expect(param1, listeningTitle);
  expect(find.text(listeningTitle), findsOneWidget);
  expect(listeningSwitchIsOn(tester), isTrue);
  expect(find.text(listeningSentence), findsOneWidget);
  // The sentence says what it does, whose recognition, the audio and the
  // microphone.
  expect(listeningSentence, contains('speech recognition'));
  expect(listeningSentence, contains('the audio stays on this device'));
  expect(listeningSentence, contains('microphone is not used'));
  expect(listeningStatusText(tester), listeningAsksOnce);
  // No recognition and no question before the listener has answered.
  expect(testRecogniser.requests, isEmpty);
  expect(testRecogniser.prepared, isEmpty);
}
