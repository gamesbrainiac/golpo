// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_text_is_following_the_audio.dart';
import './../../../steps/a_pause_finds_the_place.dart';
import './../../../steps/the_text_goes_to_the_place_and_no_button_and_no_undo_is_offered.dart';
import './../../../steps/a_pause_starts_a_recognition_that_finds_nothing.dart';
import './../../../steps/no_message_is_shown_and_nothing_has_moved.dart';

void main() {
  group('''What the Text tab shows''', () {
    testWidgets('''Found on pause''', (tester) async {
      await theTextIsFollowingTheAudio(tester);
      await aPauseFindsThePlace(tester);
      await theTextGoesToThePlaceAndNoButtonAndNoUndoIsOffered(tester);
    });
    testWidgets('''Quiet when nothing was found on pause''', (tester) async {
      await aPauseStartsARecognitionThatFindsNothing(tester);
      await noMessageIsShownAndNothingHasMoved(tester);
    });
  });
}
