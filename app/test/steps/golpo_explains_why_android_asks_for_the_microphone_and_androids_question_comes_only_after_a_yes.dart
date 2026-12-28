import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_section.dart';
import 'package:golpo/features/settings/listening_text.dart';

import '../support/listening_harness.dart';

/// Usage: Golpo explains why Android asks for the microphone, and Android's question comes only after a yes
Future<void>
golpoExplainsWhyAndroidAsksForTheMicrophoneAndAndroidsQuestionComesOnlyAfterAYes(
  WidgetTester tester,
) async {
  expect(listeningStatusText(tester), listeningExplanation);
  expect(listeningExplanation, contains('up to half a second'));
  expect(listeningSwitchIsOn(tester), isFalse);
  expect(testRecogniser.prepared, isEmpty);
  await tapExplanationButton(tester, listeningExplanationYesKey);
  expect(testRecogniser.microphoneAllowed, 1);
  expect(listeningSwitchIsOn(tester), isTrue);
}
