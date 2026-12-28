// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_reader_is_following_and_the_audio_plays_in_the_middle_of_a_paragraph.dart';
import './../../../steps/the_audio_plays_on_inside_the_paragraph.dart';
import './../../../steps/nothing_is_drawn_beside_the_text.dart';
import './../../../steps/the_listener_doubles_the_playback_speed.dart';
import './../../../steps/the_estimated_place_moves_twice_as_fast_and_nothing_is_drawn_beside_the_text.dart';
import './../../../steps/the_listener_pauses_in_the_middle_of_the_paragraph.dart';
import './../../../steps/the_estimated_place_stands_still_and_nothing_is_drawn_beside_the_text.dart';
import './../../../steps/the_audio_plays_on_into_the_next_paragraph.dart';
import './../../../steps/the_next_paragraph_is_the_estimated_one_and_nothing_is_drawn_beside_the_text.dart';

void main() {
  group('''Nothing is drawn beside the text''', () {
    testWidgets('''Nothing is drawn as the paragraph is read''', (
      tester,
    ) async {
      await theReaderIsFollowingAndTheAudioPlaysInTheMiddleOfAParagraph(tester);
      await theAudioPlaysOnInsideTheParagraph(tester);
      await nothingIsDrawnBesideTheText(tester);
    });
    testWidgets('''The text follows at twice the speed''', (tester) async {
      await theReaderIsFollowingAndTheAudioPlaysInTheMiddleOfAParagraph(tester);
      await theListenerDoublesThePlaybackSpeed(tester);
      await theEstimatedPlaceMovesTwiceAsFastAndNothingIsDrawnBesideTheText(
        tester,
      );
    });
    testWidgets('''Nothing is drawn on pause''', (tester) async {
      await theReaderIsFollowingAndTheAudioPlaysInTheMiddleOfAParagraph(tester);
      await theListenerPausesInTheMiddleOfTheParagraph(tester);
      await theEstimatedPlaceStandsStillAndNothingIsDrawnBesideTheText(tester);
    });
    testWidgets('''The text follows into the next paragraph''', (tester) async {
      await theReaderIsFollowingAndTheAudioPlaysInTheMiddleOfAParagraph(tester);
      await theAudioPlaysOnIntoTheNextParagraph(tester);
      await theNextParagraphIsTheEstimatedOneAndNothingIsDrawnBesideTheText(
        tester,
      );
    });
  });
}
