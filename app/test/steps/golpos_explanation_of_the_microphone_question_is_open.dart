import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_section.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_harness.dart';

/// Usage: Golpo's explanation of the microphone question is open
Future<void> golposExplanationOfTheMicrophoneQuestionIsOpen(
  WidgetTester tester,
) async {
  showListeningSwitchOfAndroid();
  testRecogniser.supportNow = SpeechSupport.needsPermission;
  await openListeningSettings(tester);
  await tapListeningSwitch(tester);
  expect(find.byKey(listeningExplanationYesKey), findsOneWidget);
}
