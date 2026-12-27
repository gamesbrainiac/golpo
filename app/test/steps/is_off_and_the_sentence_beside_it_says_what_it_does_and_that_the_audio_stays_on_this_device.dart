import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_section.dart';
import 'package:golpo/features/settings/listening_text.dart';

import '../support/listening_harness.dart';

/// Usage: {'Find the place by listening'} is off and the sentence beside it says what it does and that the audio stays on this device
Future<void>
isOffAndTheSentenceBesideItSaysWhatItDoesAndThatTheAudioStaysOnThisDevice(
  WidgetTester tester,
  String param1,
) async {
  expect(param1, listeningTitle);
  expect(find.text(listeningTitle), findsOneWidget);
  expect(listeningSwitchIsOn(tester), isFalse);
  expect(find.text(listeningSentence), findsOneWidget);
  // The sentence says what it does, whose recognition, the audio and the
  // microphone.
  expect(listeningSentence, contains('speech recognition'));
  expect(listeningSentence, contains('the audio stays on this device'));
  expect(listeningSentence, contains('microphone is not used'));
  // No recognition and no question before the listener asks.
  expect(testRecogniser.requests, isEmpty);
  expect(testRecogniser.prepared, isEmpty);
  expect(find.byKey(listeningStatusKey), findsNothing);
}
