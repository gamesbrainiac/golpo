// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_listener_was_never_asked_on_a_device_that_is_ready_to_listen.dart';
import './../../../steps/the_text_of_a_book_is_shown.dart';
import './../../../steps/golpo_asks_in_one_sentence_that_says_what_it_does_and_that_the_audio_stays_on_this_device_and_nothing_listens_before_the_answer.dart';
import './../../../steps/golpos_question_is_under_the_text.dart';
import './../../../steps/the_listener_answers_it_with_yes.dart';
import './../../../steps/the_switch_is_on_the_question_is_gone_and_the_place_is_found_without_a_further_question.dart';
import './../../../steps/the_listener_answers_it_with_no.dart';
import './../../../steps/the_switch_is_off_nobody_was_asked_for_a_permission_and_the_question_does_not_come_back.dart';
import './../../../steps/the_listener_closes_the_player_without_an_answer.dart';
import './../../../steps/the_listener_was_never_asked_on_an_android_device_without_the_permission_and_the_language_data.dart';
import './../../../steps/the_listener_answers_golpos_question_with_yes.dart';
import './../../../steps/the_explanation_comes_before_androids_question_then_the_question_about_language_data_and_after_a_yes_to_each_the_switch_is_on.dart';
import './../../../steps/golpos_question_is_under_the_text_and_the_system_will_ask_for_a_permission.dart';
import './../../../steps/the_listener_says_yes_to_golpo_and_no_to_the_system.dart';
import './../../../steps/the_switch_is_off_the_listener_reads_why_and_the_question_does_not_come_back.dart';
import './../../../steps/the_listener_had_turned_the_switch_on_before_and_the_permission_is_there.dart';
import './../../../steps/no_question_comes_and_golpo_listens.dart';

void main() {
  group('''Golpo asks once before it listens''', () {
    testWidgets('''The text of a book is first shown''', (tester) async {
      await theListenerWasNeverAskedOnADeviceThatIsReadyToListen(tester);
      await theTextOfABookIsShown(tester);
      await golpoAsksInOneSentenceThatSaysWhatItDoesAndThatTheAudioStaysOnThisDeviceAndNothingListensBeforeTheAnswer(
        tester,
      );
    });
    testWidgets('''Yes to the question''', (tester) async {
      await golposQuestionIsUnderTheText(tester);
      await theListenerAnswersItWithYes(tester);
      await theSwitchIsOnTheQuestionIsGoneAndThePlaceIsFoundWithoutAFurtherQuestion(
        tester,
      );
    });
    testWidgets('''No to the question''', (tester) async {
      await golposQuestionIsUnderTheText(tester);
      await theListenerAnswersItWithNo(tester);
      await theSwitchIsOffNobodyWasAskedForAPermissionAndTheQuestionDoesNotComeBack(
        tester,
      );
    });
    testWidgets('''The question is left without an answer''', (tester) async {
      await golposQuestionIsUnderTheText(tester);
      await theListenerClosesThePlayerWithoutAnAnswer(tester);
      await theSwitchIsOffNobodyWasAskedForAPermissionAndTheQuestionDoesNotComeBack(
        tester,
      );
    });
    testWidgets('''Permission and language data in the same step''', (
      tester,
    ) async {
      await theListenerWasNeverAskedOnAnAndroidDeviceWithoutThePermissionAndTheLanguageData(
        tester,
      );
      await theListenerAnswersGolposQuestionWithYes(tester);
      await theExplanationComesBeforeAndroidsQuestionThenTheQuestionAboutLanguageDataAndAfterAYesToEachTheSwitchIsOn(
        tester,
      );
    });
    testWidgets('''The system's question is answered with no''', (
      tester,
    ) async {
      await golposQuestionIsUnderTheTextAndTheSystemWillAskForAPermission(
        tester,
      );
      await theListenerSaysYesToGolpoAndNoToTheSystem(tester);
      await theSwitchIsOffTheListenerReadsWhyAndTheQuestionDoesNotComeBack(
        tester,
      );
    });
    testWidgets('''Switched on before''', (tester) async {
      await theListenerHadTurnedTheSwitchOnBeforeAndThePermissionIsThere(
        tester,
      );
      await theTextOfABookIsShown(tester);
      await noQuestionComesAndGolpoListens(tester);
    });
  });
}
