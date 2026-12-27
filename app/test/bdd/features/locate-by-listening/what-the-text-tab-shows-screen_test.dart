// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_listener_chooses_and_the_place_is_found.dart';
import './../../../steps/the_text_tab_says_and_then_the_text_goes_to_the_place_and_undo_is_offered.dart';
import './../../../steps/the_listener_chooses_and_the_result_is_not_sure.dart';
import './../../../steps/the_text_tab_says_that_the_place_was_not_found_and_that_trying_again_a_little_later_can_help_and_nothing_has_moved.dart';
import './../../../steps/a_pause_starts_a_recognition_that_finds_nothing.dart';
import './../../../steps/no_message_is_shown_and_nothing_has_moved.dart';
import './../../../steps/a_place_was_found_by_listening.dart';
import './../../../steps/the_listener_chooses_undo.dart';
import './../../../steps/the_estimate_is_as_it_was_before.dart';

void main() {
  group('''What the Text tab shows''', () {
    testWidgets('''Listening and found''', (tester) async {
      await theListenerChoosesAndThePlaceIsFound(tester, 'Find my place');
      await theTextTabSaysAndThenTheTextGoesToThePlaceAndUndoIsOffered(
        tester,
        'Listening...',
        'Place found',
      );
    }, tags: ['wip']);
    testWidgets('''Not sure''', (tester) async {
      await theListenerChoosesAndTheResultIsNotSure(tester, 'Find my place');
      await theTextTabSaysThatThePlaceWasNotFoundAndThatTryingAgainALittleLaterCanHelpAndNothingHasMoved(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Quiet when nothing was found on pause''', (tester) async {
      await aPauseStartsARecognitionThatFindsNothing(tester);
      await noMessageIsShownAndNothingHasMoved(tester);
    }, tags: ['wip']);
    testWidgets('''Undo''', (tester) async {
      await aPlaceWasFoundByListening(tester);
      await theListenerChoosesUndo(tester);
      await theEstimateIsAsItWasBefore(tester);
    }, tags: ['wip']);
  });
}
