// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_language_data_for_the_text_is_missing.dart';
import './../../../steps/the_question_about_it_stays_until_the_listener_answers_it.dart';
import './../../../steps/listening_is_on_and_the_language_data_of_a_books_language_is_missing.dart';
import './../../../steps/the_listener_answers_the_question_about_the_data_with.dart';
import './../../../steps/listening_stays_on_for_the_other_languages_the_estimate_serves_for_this_one_and_the_question_does_not_come_back_and_one_line_says_so.dart';

void main() {
  group('''Messages of the Text tab do not stay''', () {
    testWidgets('''A question stays''', (tester) async {
      await theLanguageDataForTheTextIsMissing(tester);
      await theQuestionAboutItStaysUntilTheListenerAnswersIt(tester);
    });
    testWidgets(
      '''A no to the data of a further language counts for that language only''',
      (tester) async {
        await listeningIsOnAndTheLanguageDataOfABooksLanguageIsMissing(tester);
        await theListenerAnswersTheQuestionAboutTheDataWith(tester, 'Not now');
        await listeningStaysOnForTheOtherLanguagesTheEstimateServesForThisOneAndTheQuestionDoesNotComeBackAndOneLineSaysSo(
          tester,
        );
      },
    );
  });
}
