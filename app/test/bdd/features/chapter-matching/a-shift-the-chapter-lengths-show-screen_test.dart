// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_chapter_lengths_of_a_linked_text_suggest_a_correction_from_audio_chapter.dart';
import './../../../steps/the_card_and_the_review_screen_say_and_no_match_has_moved.dart';
import './../../../steps/the_user_accepts_the_suggested_correction_on_the_card.dart';
import './../../../steps/the_card_says_and_undo_there_gives_the_old_matches_back.dart';
import './../../../steps/the_user_leaves_the_suggested_correction.dart';
import './../../../steps/the_line_is_gone_from_the_card_and_the_review_screen_and_no_match_has_moved.dart';
import './../../../steps/a_screen_reader_user_meets_the_suggested_correction_with_text_at_on_a_screen_points_wide.dart';
import './../../../steps/the_sentence_is_read_before_two_buttons_that_name_their_action_each_at_least_points_in_size.dart';

void main() {
  group('''A shift the chapter lengths show is suggested, on the screen''', () {
    testWidgets('''The line on the card and on the review screen''', (
      tester,
    ) async {
      await theChapterLengthsOfALinkedTextSuggestACorrectionFromAudioChapter(
        tester,
        6,
      );
      await theCardAndTheReviewScreenSayAndNoMatchHasMoved(
        tester,
        'From audio chapter 6 on, the text seems to be one chapter off.',
      );
    });
    testWidgets('''Accepting on the card''', (tester) async {
      await theUserAcceptsTheSuggestedCorrectionOnTheCard(tester);
      await theCardSaysAndUndoThereGivesTheOldMatchesBack(
        tester,
        '6 later chapters moved too',
      );
    });
    testWidgets('''Leaving it''', (tester) async {
      await theUserLeavesTheSuggestedCorrection(tester);
      await theLineIsGoneFromTheCardAndTheReviewScreenAndNoMatchHasMoved(
        tester,
      );
    });
    testWidgets('''The suggestion with a screen reader and large text''', (
      tester,
    ) async {
      await aScreenReaderUserMeetsTheSuggestedCorrectionWithTextAtOnAScreenPointsWide(
        tester,
        200,
        320,
      );
      await theSentenceIsReadBeforeTwoButtonsThatNameTheirActionEachAtLeastPointsInSize(
        tester,
        44,
      );
    });
  });
}
