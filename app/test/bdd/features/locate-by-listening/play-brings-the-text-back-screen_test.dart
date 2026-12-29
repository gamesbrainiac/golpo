// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_switch_is_on_and_the_text_tab_is_showing.dart';
import './../../../steps/a_pause_finds_the_place.dart';
import './../../../steps/the_position_button_was_not_shown_at_any_time.dart';
import './../../../steps/the_listener_has_scrolled_away_the_text_no_longer_follows_and_the_book_is_paused.dart';
import './../../../steps/the_listener_plays_and_there_is_no_answer_yet.dart';
import './../../../steps/the_text_is_at_the_estimated_place_and_follows_the_audio.dart';
import './../../../steps/the_listener_plays_and_the_result_is_not_sure.dart';
import './../../../steps/play_is_pressed_on_a_headset.dart';
import './../../../steps/the_listener_has_pressed_play_and_there_is_no_answer_yet.dart';
import './../../../steps/the_listener_scrolls_away_and_then_the_place_is_found.dart';
import './../../../steps/the_text_stays_where_the_listener_scrolled_to.dart';
import './../../../steps/the_listener_has_scrolled_away_and_the_text_no_longer_follows.dart';
import './../../../steps/the_listener_pauses.dart';

void main() {
  group('''Play brings the text back''', () {
    testWidgets('''No position button while listening works''', (tester) async {
      await theSwitchIsOnAndTheTextTabIsShowing(tester);
      await aPauseFindsThePlace(tester);
      await thePositionButtonWasNotShownAtAnyTime(tester);
    });
    testWidgets('''Back to the audio before the answer''', (tester) async {
      await theListenerHasScrolledAwayTheTextNoLongerFollowsAndTheBookIsPaused(
        tester,
      );
      await theListenerPlaysAndThereIsNoAnswerYet(tester);
      await theTextIsAtTheEstimatedPlaceAndFollowsTheAudio(tester);
    });
    testWidgets('''Back to the audio without a place''', (tester) async {
      await theListenerHasScrolledAwayTheTextNoLongerFollowsAndTheBookIsPaused(
        tester,
      );
      await theListenerPlaysAndTheResultIsNotSure(tester);
      await theTextIsAtTheEstimatedPlaceAndFollowsTheAudio(tester);
    });
    testWidgets('''Play on a headset''', (tester) async {
      await theListenerHasScrolledAwayTheTextNoLongerFollowsAndTheBookIsPaused(
        tester,
      );
      await playIsPressedOnAHeadset(tester);
      await theTextIsAtTheEstimatedPlaceAndFollowsTheAudio(tester);
    });
    testWidgets('''Scrolling after play''', (tester) async {
      await theListenerHasPressedPlayAndThereIsNoAnswerYet(tester);
      await theListenerScrollsAwayAndThenThePlaceIsFound(tester);
      await theTextStaysWhereTheListenerScrolledTo(tester);
    });
    testWidgets('''Pause leaves a scrolled text alone''', (tester) async {
      await theListenerHasScrolledAwayAndTheTextNoLongerFollows(tester);
      await theListenerPauses(tester);
      await theTextStaysWhereTheListenerScrolledTo(tester);
    });
  });
}
