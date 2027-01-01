// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['settings-overview', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_listener_has_typed_an_address_on_the_ai_summaries_page_and_goes_back.dart';
import './../../../steps/golpo_asks_before_it_drops_what_was_typed_and_leaves_the_page_as_it_was.dart';
import './../../../steps/the_listener_has_typed_an_address_on_the_ai_summaries_page_goes_back_and_chooses_to_leave_without_saving.dart';
import './../../../steps/the_overview_is_open_and_the_page_no_longer_has_what_was_typed.dart';
import './../../../steps/the_listener_has_typed_a_token_on_the_ai_summaries_page_beside_the_list_and_taps_the_plugins_row.dart';
import './../../../steps/golpo_asks_and_the_plugins_page_opens_only_after_the_listener_chose_to_leave.dart';
import './../../../steps/the_listener_has_typed_a_token_on_the_ai_summaries_page_and_taps_another_tab_of_the_app.dart';
import './../../../steps/golpo_asks_and_the_tab_opens_only_after_the_listener_chose_to_leave.dart';
import './../../../steps/the_listener_has_typed_a_token_on_the_ai_summaries_page_and_a_notification_opens_the_downloads_tab.dart';
import './../../../steps/the_listener_has_typed_another_address_for_the_only_ai_source_and_taps.dart';
import './../../../steps/golpo_asks_and_the_page_for_a_new_source_opens_only_after_the_listener_chose_to_leave.dart';
import './../../../steps/the_listener_types_the_address_that_is_already_saved_and_goes_back.dart';
import './../../../steps/the_overview_is_open_without_a_question.dart';
import './../../../steps/the_listener_has_typed_an_address_and_a_token_and_turns_the_device.dart';
import './../../../steps/no_question_is_shown_and_both_are_still_there.dart';
import './../../../steps/golpo_asks_about_a_typed_address_and_token.dart';
import './../../../steps/the_question_names_neither_of_them_also_for_a_screen_reader.dart';

void main() {
  group('''Nothing typed is lost without a word''', () {
    testWidgets('''Going back asks first''', (tester) async {
      await theListenerHasTypedAnAddressOnTheAiSummariesPageAndGoesBack(tester);
      await golpoAsksBeforeItDropsWhatWasTypedAndLeavesThePageAsItWas(
        tester,
        'Keep editing',
      );
    });
    testWidgets('''Leaving without saving drops it''', (tester) async {
      await theListenerHasTypedAnAddressOnTheAiSummariesPageGoesBackAndChoosesToLeaveWithoutSaving(
        tester,
      );
      await theOverviewIsOpenAndThePageNoLongerHasWhatWasTyped(tester);
    });
    testWidgets('''Another row asks first''', (tester) async {
      await theListenerHasTypedATokenOnTheAiSummariesPageBesideTheListAndTapsThePluginsRow(
        tester,
      );
      await golpoAsksAndThePluginsPageOpensOnlyAfterTheListenerChoseToLeave(
        tester,
      );
    });
    testWidgets('''Another tab asks first''', (tester) async {
      await theListenerHasTypedATokenOnTheAiSummariesPageAndTapsAnotherTabOfTheApp(
        tester,
      );
      await golpoAsksAndTheTabOpensOnlyAfterTheListenerChoseToLeave(tester);
    });
    testWidgets('''A link asks first''', (tester) async {
      await theListenerHasTypedATokenOnTheAiSummariesPageAndANotificationOpensTheDownloadsTab(
        tester,
      );
      await golpoAsksAndTheTabOpensOnlyAfterTheListenerChoseToLeave(tester);
    });
    testWidgets('''Adding another source asks first''', (tester) async {
      await theListenerHasTypedAnotherAddressForTheOnlyAiSourceAndTaps(
        tester,
        'Add another source',
      );
      await golpoAsksAndThePageForANewSourceOpensOnlyAfterTheListenerChoseToLeave(
        tester,
      );
    });
    testWidgets('''Nothing to lose, no question''', (tester) async {
      await theListenerTypesTheAddressThatIsAlreadySavedAndGoesBack(tester);
      await theOverviewIsOpenWithoutAQuestion(tester);
    });
    testWidgets('''Turning the device neither asks nor loses anything''', (
      tester,
    ) async {
      await theListenerHasTypedAnAddressAndATokenAndTurnsTheDevice(tester);
      await noQuestionIsShownAndBothAreStillThere(tester);
    });
    testWidgets('''The question does not show what was typed''', (
      tester,
    ) async {
      await golpoAsksAboutATypedAddressAndToken(tester);
      await theQuestionNamesNeitherOfThemAlsoForAScreenReader(tester);
    });
  });
}
