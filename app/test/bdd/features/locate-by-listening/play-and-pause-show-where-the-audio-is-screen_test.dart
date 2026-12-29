// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_text_is_following_the_audio.dart';
import './../../../steps/a_pause_finds_the_place.dart';
import './../../../steps/the_sentence_that_was_heard_is_highlighted_and_seconds_later_it_is_not.dart';
import './../../../steps/a_pause_found_the_place_a_moment_ago.dart';
import './../../../steps/the_listener_plays_on.dart';
import './../../../steps/the_sentence_that_was_heard_is_highlighted_again_without_a_second_recognition.dart';
import './../../../steps/the_listener_pauses_plays_on_and_the_place_is_found_seconds_later.dart';
import './../../../steps/the_sentence_the_audio_has_reached_by_then_is_highlighted_not_the_one_that_was_heard.dart';
import './../../../steps/the_listener_has_scrolled_away_and_the_text_no_longer_follows.dart';
import './../../../steps/nothing_is_highlighted.dart';
import './../../../steps/the_listener_pauses_and_the_result_is_not_sure.dart';
import './../../../steps/the_sentence_that_was_heard_is_highlighted.dart';
import './../../../steps/the_listener_scrolls_the_text.dart';
import './../../../steps/the_highlight_is_gone.dart';

void main() {
  group('''Play and pause show where the audio is''', () {
    testWidgets('''The sentence that was heard''', (tester) async {
      await theTextIsFollowingTheAudio(tester);
      await aPauseFindsThePlace(tester);
      await theSentenceThatWasHeardIsHighlightedAndSecondsLaterItIsNot(
        tester,
        3,
      );
    });
    testWidgets('''The place is known already''', (tester) async {
      await aPauseFoundThePlaceAMomentAgo(tester);
      await theListenerPlaysOn(tester);
      await theSentenceThatWasHeardIsHighlightedAgainWithoutASecondRecognition(
        tester,
      );
    });
    testWidgets('''The answer comes while the book plays on''', (tester) async {
      await theTextIsFollowingTheAudio(tester);
      await theListenerPausesPlaysOnAndThePlaceIsFoundSecondsLater(tester, 8);
      await theSentenceTheAudioHasReachedByThenIsHighlightedNotTheOneThatWasHeard(
        tester,
      );
    });
    testWidgets('''Nothing is highlighted in a text that was scrolled away''', (
      tester,
    ) async {
      await theListenerHasScrolledAwayAndTheTextNoLongerFollows(tester);
      await aPauseFindsThePlace(tester);
      await nothingIsHighlighted(tester);
    });
    testWidgets('''Nothing is highlighted without a place''', (tester) async {
      await theTextIsFollowingTheAudio(tester);
      await theListenerPausesAndTheResultIsNotSure(tester);
      await nothingIsHighlighted(tester);
    });
    testWidgets('''Scrolling ends the highlight''', (tester) async {
      await theSentenceThatWasHeardIsHighlighted(tester);
      await theListenerScrollsTheText(tester);
      await theHighlightIsGone(tester);
    });
  });
}
