// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_text_is_following_the_audio.dart';
import './../../../steps/the_listener_chooses_and_the_place_is_found.dart';
import './../../../steps/the_sentence_that_was_heard_is_highlighted_and_seconds_later_it_is_not.dart';
import './../../../steps/a_pause_finds_the_place.dart';
import './../../../steps/the_text_goes_to_the_place_and_nothing_is_highlighted.dart';
import './../../../steps/the_listener_chooses_and_the_result_is_not_sure.dart';
import './../../../steps/nothing_is_highlighted.dart';
import './../../../steps/the_sentence_that_was_heard_is_highlighted.dart';
import './../../../steps/the_listener_scrolls_the_text.dart';
import './../../../steps/the_highlight_is_gone.dart';

void main() {
  group('''A tap shows the text it went to''', () {
    testWidgets('''The sentence that was heard''', (tester) async {
      await theTextIsFollowingTheAudio(tester);
      await theListenerChoosesAndThePlaceIsFound(tester, 'Find my place');
      await theSentenceThatWasHeardIsHighlightedAndSecondsLaterItIsNot(
        tester,
        3,
      );
    });
    testWidgets('''Nothing is highlighted without a tap''', (tester) async {
      await theTextIsFollowingTheAudio(tester);
      await aPauseFindsThePlace(tester);
      await theTextGoesToThePlaceAndNothingIsHighlighted(tester);
    });
    testWidgets('''Nothing is highlighted without a place''', (tester) async {
      await theTextIsFollowingTheAudio(tester);
      await theListenerChoosesAndTheResultIsNotSure(tester, 'Find my place');
      await nothingIsHighlighted(tester);
    });
    testWidgets('''Scrolling ends the highlight''', (tester) async {
      await theSentenceThatWasHeardIsHighlighted(tester);
      await theListenerScrollsTheText(tester);
      await theHighlightIsGone(tester);
    });
  });
}
