// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-summaries'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_has_heard_up_to_the_middle_of_chapter.dart';
import './../../../steps/the_user_asks_for_the_story_so_far.dart';
import './../../../steps/no_text_after_that_place_is_sent.dart';
import './../../../steps/the_user_asks_about_a_character_whose_name_does_not_occur_in_the_text_heard_so_far.dart';
import './../../../steps/the_user_is_told_so_and_no_request_is_sent.dart';
import './../../../steps/a_chapter_that_does_not_fit_the_context_size.dart';
import './../../../steps/the_chapter_is_summarised.dart';
import './../../../steps/it_is_summarised_in_parts_and_the_summary_covers_the_whole_chapter.dart';
import './../../../steps/the_server_reports_that_it_read_far_less_than_was_sent.dart';
import './../../../steps/no_summary_is_shown_and_the_user_is_told_to_raise_the_context_size_of_the_server.dart';
import './../../../steps/a_stored_summary_of_a_chapter.dart';
import './../../../steps/the_user_asks_for_the_same_summary_again_and_has_not_listened_further.dart';
import './../../../steps/the_stored_one_is_shown_without_a_request.dart';
import './../../../steps/a_book_has_no_attached_text.dart';
import './../../../steps/no_summary_is_offered_and_the_user_is_told_that_a_text_is_needed.dart';

void main() {
  group('''Summaries of what was heard''', () {
    testWidgets('''Story so far without spoilers''', (tester) async {
      await theUserHasHeardUpToTheMiddleOfChapter(tester, 6);
      await theUserAsksForTheStorySoFar(tester);
      await noTextAfterThatPlaceIsSent(tester);
    }, tags: ['wip', 'domain']);
    testWidgets('''A name that has not occurred''', (tester) async {
      await theUserAsksAboutACharacterWhoseNameDoesNotOccurInTheTextHeardSoFar(
        tester,
      );
      await theUserIsToldSoAndNoRequestIsSent(tester);
    }, tags: ['wip', 'domain']);
    testWidgets('''A chapter longer than the model can read''', (tester) async {
      await aChapterThatDoesNotFitTheContextSize(tester);
      await theChapterIsSummarised(tester);
      await itIsSummarisedInPartsAndTheSummaryCoversTheWholeChapter(tester);
    }, tags: ['wip', 'domain']);
    testWidgets('''The server cut the text off''', (tester) async {
      await theServerReportsThatItReadFarLessThanWasSent(tester);
      await noSummaryIsShownAndTheUserIsToldToRaiseTheContextSizeOfTheServer(
        tester,
      );
    }, tags: ['wip', 'domain']);
    testWidgets('''Asked again''', (tester) async {
      await aStoredSummaryOfAChapter(tester);
      await theUserAsksForTheSameSummaryAgainAndHasNotListenedFurther(tester);
      await theStoredOneIsShownWithoutARequest(tester);
    }, tags: ['wip', 'domain']);
    testWidgets('''A book without a text''', (tester) async {
      await aBookHasNoAttachedText(tester);
      await noSummaryIsOfferedAndTheUserIsToldThatATextIsNeeded(tester);
    }, tags: ['wip', 'widget']);
  });
}
