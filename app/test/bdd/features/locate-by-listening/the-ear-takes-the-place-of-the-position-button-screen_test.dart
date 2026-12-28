// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_switch_is_on_and_the_text_tab_is_showing.dart';
import './../../../steps/the_listener_chooses_and_the_place_is_found.dart';
import './../../../steps/the_position_button_was_not_shown_at_any_time.dart';
import './../../../steps/the_switch_is_on_and_the_text_was_left_at_a_place_the_listener_had_scrolled_to.dart';
import './../../../steps/the_listener_opens_the_text_tab_again.dart';
import './../../../steps/the_text_is_at_the_estimated_place_and_follows_the_audio.dart';
import './../../../steps/the_listener_has_scrolled_away_and_the_text_no_longer_follows.dart';
import './../../../steps/the_listener_chooses_and_there_is_no_answer_yet.dart';
import './../../../steps/the_listener_chooses_and_the_result_is_not_sure.dart';
import './../../../steps/the_listener_chose_and_there_is_no_answer_yet.dart';
import './../../../steps/the_listener_scrolls_away_and_then_the_place_is_found.dart';
import './../../../steps/the_text_stays_where_the_listener_scrolled_to.dart';

void main() {
  group('''The ear takes the place of the position button''', () {
    testWidgets('''One button while listening works''', (tester) async {
      await theSwitchIsOnAndTheTextTabIsShowing(tester);
      await theListenerChoosesAndThePlaceIsFound(tester, 'Find my place');
      await thePositionButtonWasNotShownAtAnyTime(tester);
    });
    testWidgets('''Opening the text follows the audio''', (tester) async {
      await theSwitchIsOnAndTheTextWasLeftAtAPlaceTheListenerHadScrolledTo(
        tester,
      );
      await theListenerOpensTheTextTabAgain(tester);
      await theTextIsAtTheEstimatedPlaceAndFollowsTheAudio(tester);
    });
    testWidgets('''Back to the audio before the answer''', (tester) async {
      await theListenerHasScrolledAwayAndTheTextNoLongerFollows(tester);
      await theListenerChoosesAndThereIsNoAnswerYet(tester, 'Find my place');
      await theTextIsAtTheEstimatedPlaceAndFollowsTheAudio(tester);
    });
    testWidgets('''Back to the audio without a place''', (tester) async {
      await theListenerHasScrolledAwayAndTheTextNoLongerFollows(tester);
      await theListenerChoosesAndTheResultIsNotSure(tester, 'Find my place');
      await theTextIsAtTheEstimatedPlaceAndFollowsTheAudio(tester);
    });
    testWidgets('''Scrolling after the tap''', (tester) async {
      await theListenerChoseAndThereIsNoAnswerYet(tester, 'Find my place');
      await theListenerScrollsAwayAndThenThePlaceIsFound(tester);
      await theTextStaysWhereTheListenerScrolledTo(tester);
    });
  });
}
