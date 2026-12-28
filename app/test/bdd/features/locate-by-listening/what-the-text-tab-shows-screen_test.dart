// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_listener_chooses_and_the_place_is_found.dart';
import './../../../steps/the_ear_shows_that_it_is_listening_and_then_the_found_state_the_text_goes_to_the_place_and_undo_is_offered_below_the_text.dart';
import './../../../steps/the_text_is_following_the_audio.dart';
import './../../../steps/the_listener_chooses_and_the_result_is_not_sure.dart';
import './../../../steps/the_ear_shows_the_not_found_state_and_nothing_has_moved.dart';
import './../../../steps/a_pause_starts_a_recognition_that_finds_nothing.dart';
import './../../../steps/no_message_is_shown_the_ear_is_as_it_was_and_nothing_has_moved.dart';
import './../../../steps/a_place_was_found_by_listening.dart';
import './../../../steps/the_listener_chooses_undo.dart';
import './../../../steps/the_estimate_is_as_it_was_before_and_the_ear_is_grey.dart';

void main() {
  group('''What the Text tab shows''', () {
    testWidgets('''Listening and found''', (tester) async {
      await theListenerChoosesAndThePlaceIsFound(tester, 'Find my place');
      await theEarShowsThatItIsListeningAndThenTheFoundStateTheTextGoesToThePlaceAndUndoIsOfferedBelowTheText(
        tester,
      );
    });
    testWidgets('''Not sure''', (tester) async {
      await theTextIsFollowingTheAudio(tester);
      await theListenerChoosesAndTheResultIsNotSure(tester, 'Find my place');
      await theEarShowsTheNotFoundStateAndNothingHasMoved(tester);
    });
    testWidgets('''Quiet when nothing was found on pause''', (tester) async {
      await aPauseStartsARecognitionThatFindsNothing(tester);
      await noMessageIsShownTheEarIsAsItWasAndNothingHasMoved(tester);
    });
    testWidgets('''Undo''', (tester) async {
      await aPlaceWasFoundByListening(tester);
      await theListenerChoosesUndo(tester);
      await theEstimateIsAsItWasBeforeAndTheEarIsGrey(tester);
    });
  });
}
