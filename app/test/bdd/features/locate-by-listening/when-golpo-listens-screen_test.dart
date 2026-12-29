// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_switch_is_on_and_the_text_tab_is_showing.dart';
import './../../../steps/the_listener_pauses_and_stays_paused_for_one_second.dart';
import './../../../steps/one_recognition_runs_for_the_current_position.dart';
import './../../../steps/the_book_is_paused_at_a_place_that_was_not_found_and_the_text_tab_is_showing.dart';
import './../../../steps/the_listener_plays_and_it_plays_for_one_second.dart';
import './../../../steps/the_switch_is_on_and_cover_is_showing.dart';
import './../../../steps/the_listener_pauses.dart';
import './../../../steps/no_recognition_runs.dart';
import './../../../steps/the_switch_is_on.dart';
import './../../../steps/the_listener_changes_from_cover_to_text.dart';
import './../../../steps/one_recognition_runs_for_the_current_position_and_playback_goes_on_as_before.dart';

void main() {
  group('''When Golpo listens''', () {
    testWidgets('''Pause with the text showing''', (tester) async {
      await theSwitchIsOnAndTheTextTabIsShowing(tester);
      await theListenerPausesAndStaysPausedForOneSecond(tester);
      await oneRecognitionRunsForTheCurrentPosition(tester);
    });
    testWidgets('''Play with the text showing''', (tester) async {
      await theBookIsPausedAtAPlaceThatWasNotFoundAndTheTextTabIsShowing(
        tester,
      );
      await theListenerPlaysAndItPlaysForOneSecond(tester);
      await oneRecognitionRunsForTheCurrentPosition(tester);
    });
    testWidgets('''Pause under the cover''', (tester) async {
      await theSwitchIsOnAndCoverIsShowing(tester);
      await theListenerPauses(tester);
      await noRecognitionRuns(tester);
    });
    testWidgets('''Text tab is opened''', (tester) async {
      await theSwitchIsOn(tester);
      await theListenerChangesFromCoverToText(tester);
      await oneRecognitionRunsForTheCurrentPositionAndPlaybackGoesOnAsBefore(
        tester,
      );
    });
  });
}
