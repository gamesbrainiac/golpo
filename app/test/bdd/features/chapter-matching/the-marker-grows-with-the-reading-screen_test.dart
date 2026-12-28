// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_reader_is_following_and_the_audio_plays_in_the_middle_of_a_paragraph.dart';
import './../../../steps/the_audio_plays_on_inside_the_paragraph.dart';
import './../../../steps/the_bar_still_starts_at_the_top_of_the_paragraph_and_its_end_is_further_down.dart';
import './../../../steps/the_listener_doubles_the_playback_speed.dart';
import './../../../steps/the_bar_grows_twice_as_fast.dart';
import './../../../steps/the_listener_pauses_in_the_middle_of_the_paragraph.dart';
import './../../../steps/the_bar_does_not_grow.dart';
import './../../../steps/the_audio_plays_on_into_the_next_paragraph.dart';
import './../../../steps/a_short_bar_is_at_the_top_of_the_next_paragraph_and_no_other_is_drawn.dart';

void main() {
  group('''The marker grows with the reading''', () {
    testWidgets('''The bar grows as the paragraph is read''', (tester) async {
      await theReaderIsFollowingAndTheAudioPlaysInTheMiddleOfAParagraph(tester);
      await theAudioPlaysOnInsideTheParagraph(tester);
      await theBarStillStartsAtTheTopOfTheParagraphAndItsEndIsFurtherDown(
        tester,
      );
    });
    testWidgets('''Twice the speed''', (tester) async {
      await theReaderIsFollowingAndTheAudioPlaysInTheMiddleOfAParagraph(tester);
      await theListenerDoublesThePlaybackSpeed(tester);
      await theBarGrowsTwiceAsFast(tester);
    });
    testWidgets('''The bar stands still on pause''', (tester) async {
      await theReaderIsFollowingAndTheAudioPlaysInTheMiddleOfAParagraph(tester);
      await theListenerPausesInTheMiddleOfTheParagraph(tester);
      await theBarDoesNotGrow(tester);
    });
    testWidgets('''The next paragraph starts a new bar''', (tester) async {
      await theReaderIsFollowingAndTheAudioPlaysInTheMiddleOfAParagraph(tester);
      await theAudioPlaysOnIntoTheNextParagraph(tester);
      await aShortBarIsAtTheTopOfTheNextParagraphAndNoOtherIsDrawn(tester);
    });
  });
}
