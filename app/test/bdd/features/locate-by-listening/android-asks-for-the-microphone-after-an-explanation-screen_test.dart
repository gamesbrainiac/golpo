// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/an_android_device_that_needs_the_microphone_permission_for_its_speech_recognition.dart';
import './../../../steps/the_listener_turns_the_switch_on.dart';
import './../../../steps/golpo_explains_why_android_asks_for_the_microphone_and_androids_question_comes_only_after_a_yes.dart';
import './../../../steps/golpos_explanation_of_the_microphone_question_is_open.dart';
import './../../../steps/the_listener_answers_the_explanation_with_no.dart';
import './../../../steps/the_switch_is_off_without_a_message_and_android_has_asked_nothing.dart';

void main() {
  group('''Android asks for the microphone after an explanation''', () {
    testWidgets('''Golpo explains before Android asks''', (tester) async {
      await anAndroidDeviceThatNeedsTheMicrophonePermissionForItsSpeechRecognition(
        tester,
      );
      await theListenerTurnsTheSwitchOn(tester);
      await golpoExplainsWhyAndroidAsksForTheMicrophoneAndAndroidsQuestionComesOnlyAfterAYes(
        tester,
      );
    });
    testWidgets('''The explanation is answered with no''', (tester) async {
      await golposExplanationOfTheMicrophoneQuestionIsOpen(tester);
      await theListenerAnswersTheExplanationWithNo(tester);
      await theSwitchIsOffWithoutAMessageAndAndroidHasAskedNothing(tester);
    });
  });
}
