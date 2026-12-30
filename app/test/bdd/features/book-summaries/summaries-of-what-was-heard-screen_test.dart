// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-summaries', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_book_has_no_attached_text.dart';
import './../../../steps/no_summary_is_offered_and_the_user_is_told_that_a_text_is_needed.dart';
import './../../../steps/a_summary_of_the_story_so_far_was_made.dart';
import './../../../steps/the_user_listens_further_and_opens_recap_again.dart';
import './../../../steps/that_summary_is_still_shown_and_says_that_there_is_more_since_then.dart';
import './../../../steps/a_new_one_is_made_only_when_the_user_asks_for_it.dart';
import './../../../steps/a_book_with_a_known_position_and_no_recorded_audio_before_it.dart';
import './../../../steps/the_user_opens_recap.dart';
import './../../../steps/the_user_is_asked_once_whether_everything_up_to_that_chapter_was_heard_and_only_a_yes_makes_it_count.dart';

void main() {
  group('''Summaries of what was heard''', () {
    testWidgets('''A book without a text''', (tester) async {
      await aBookHasNoAttachedText(tester);
      await noSummaryIsOfferedAndTheUserIsToldThatATextIsNeeded(tester);
    });
    testWidgets('''Listened further''', (tester) async {
      await aSummaryOfTheStorySoFarWasMade(tester);
      await theUserListensFurtherAndOpensRecapAgain(tester);
      await thatSummaryIsStillShownAndSaysThatThereIsMoreSinceThen(tester);
      await aNewOneIsMadeOnlyWhenTheUserAsksForIt(tester);
    });
    testWidgets('''A book that was begun before''', (tester) async {
      await aBookWithAKnownPositionAndNoRecordedAudioBeforeIt(tester);
      await theUserOpensRecap(tester);
      await theUserIsAskedOnceWhetherEverythingUpToThatChapterWasHeardAndOnlyAYesMakesItCount(
        tester,
      );
    });
  });
}
