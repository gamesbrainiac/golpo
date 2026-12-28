// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_holds_a_book_with_the_same_audiobook_twice.dart';
import './../../../steps/the_app_is_opened_on_the_library_tab.dart';
import './../../../steps/the_row_of_the_book_says_that_it_holds_the_same_audiobook_twice.dart';
import './../../../steps/the_listener_opens_the_choice_of_copies.dart';
import './../../../steps/both_copies_are_named_and_one_is_preselected.dart';
import './../../../steps/the_listener_confirms_keeping_both_copies.dart';
import './../../../steps/both_copies_stay_and_the_notice_is_gone.dart';
import './../../../steps/the_listener_confirms_the_first_copy.dart';
import './../../../steps/only_the_first_copy_is_left.dart';
import './../../../steps/the_listener_opens_the_choice_of_copies_at_points_with_percent_text.dart';
import './../../../steps/every_choice_and_button_can_be_reached.dart';

void main() {
  group('''Choosing which copy of an audiobook stays''', () {
    testWidgets('''A book from before is noticed''', (tester) async {
      await theLibraryHoldsABookWithTheSameAudiobookTwice(tester);
      await theAppIsOpenedOnTheLibraryTab(tester);
      await theRowOfTheBookSaysThatItHoldsTheSameAudiobookTwice(tester);
    });
    testWidgets('''The choice names the copies''', (tester) async {
      await theLibraryHoldsABookWithTheSameAudiobookTwice(tester);
      await theListenerOpensTheChoiceOfCopies(tester);
      await bothCopiesAreNamedAndOneIsPreselected(tester);
    });
    testWidgets('''Keep both is remembered''', (tester) async {
      await theLibraryHoldsABookWithTheSameAudiobookTwice(tester);
      await theListenerOpensTheChoiceOfCopies(tester);
      await theListenerConfirmsKeepingBothCopies(tester);
      await bothCopiesStayAndTheNoticeIsGone(tester);
    });
    testWidgets('''Keeping one copy frees the space of the other''', (
      tester,
    ) async {
      await theLibraryHoldsABookWithTheSameAudiobookTwice(tester);
      await theListenerOpensTheChoiceOfCopies(tester);
      await theListenerConfirmsTheFirstCopy(tester);
      await onlyTheFirstCopyIsLeft(tester);
    });
    testWidgets('''The choice fits large text and a screen reader''', (
      tester,
    ) async {
      await theLibraryHoldsABookWithTheSameAudiobookTwice(tester);
      await theListenerOpensTheChoiceOfCopiesAtPointsWithPercentText(
        tester,
        320,
        200,
      );
      await everyChoiceAndButtonCanBeReached(tester);
    });
  });
}
