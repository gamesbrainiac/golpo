// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/does_not_find_the_place.dart';
import './../../../steps/the_reason_is_shown_is_gone_after_a_few_seconds_and_the_ear_keeps_the_not_found_state.dart';
import './../../../steps/the_ear_shows_the_not_found_state_and_the_reason_is_gone.dart';
import './../../../steps/the_listener_presses_the_ear_long.dart';
import './../../../steps/the_reason_is_shown_again.dart';
import './../../../steps/the_language_data_for_the_text_is_missing.dart';
import './../../../steps/the_question_about_it_stays_until_the_listener_answers_it.dart';

void main() {
  group('''Messages of the Text tab do not stay''', () {
    testWidgets('''The reason goes by itself''', (tester) async {
      await doesNotFindThePlace(tester, 'Find my place');
      await theReasonIsShownIsGoneAfterAFewSecondsAndTheEarKeepsTheNotFoundState(
        tester,
      );
    });
    testWidgets('''Read the reason again''', (tester) async {
      await theEarShowsTheNotFoundStateAndTheReasonIsGone(tester);
      await theListenerPressesTheEarLong(tester);
      await theReasonIsShownAgain(tester);
    });
    testWidgets('''A question stays''', (tester) async {
      await theLanguageDataForTheTextIsMissing(tester);
      await theQuestionAboutItStaysUntilTheListenerAnswersIt(tester);
    });
  });
}
