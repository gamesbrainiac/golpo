// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-summaries', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/two_sources_are_saved_and_the_user_chooses_the_other_one.dart';
import './../../../steps/the_next_summary_of_any_book_is_made_with_it_and_the_first_one_keeps_its_key.dart';
import './../../../steps/the_user_chooses_a_source_they_have_not_agreed_to_send_text_to.dart';
import './../../../steps/golpo_asks_before_any_text_is_sent_to_it.dart';
import './../../../steps/the_source_in_use_cannot_be_reached_and_another_one_is_saved.dart';
import './../../../steps/the_user_is_told_so_and_nothing_is_sent_to_the_other_one.dart';
import './../../../steps/golpo_is_updated_with_a_server_already_set_up.dart';
import './../../../steps/it_is_the_source_in_use_with_its_key_model_context_size_and_consent.dart';
import './../../../steps/the_user_adds_a_source_at_another_address_beside_one_with_a_token.dart';
import './../../../steps/the_token_and_the_consent_stay_with_the_first_source_and_the_new_one_receives_neither.dart';

void main() {
  group('''Several AI sources''', () {
    testWidgets('''Another source is chosen''', (tester) async {
      await twoSourcesAreSavedAndTheUserChoosesTheOtherOne(tester);
      await theNextSummaryOfAnyBookIsMadeWithItAndTheFirstOneKeepsItsKey(
        tester,
      );
    });
    testWidgets('''Each source needs its own consent''', (tester) async {
      await theUserChoosesASourceTheyHaveNotAgreedToSendTextTo(tester);
      await golpoAsksBeforeAnyTextIsSentToIt(tester);
    });
    testWidgets('''The source in use cannot be reached''', (tester) async {
      await theSourceInUseCannotBeReachedAndAnotherOneIsSaved(tester);
      await theUserIsToldSoAndNothingIsSentToTheOtherOne(tester);
    });
    testWidgets('''The server set up before is kept''', (tester) async {
      await golpoIsUpdatedWithAServerAlreadySetUp(tester);
      await itIsTheSourceInUseWithItsKeyModelContextSizeAndConsent(tester);
    });
    testWidgets('''A new source gets nothing of another''', (tester) async {
      await theUserAddsASourceAtAnotherAddressBesideOneWithAToken(tester);
      await theTokenAndTheConsentStayWithTheFirstSourceAndTheNewOneReceivesNeither(
        tester,
      );
    });
  });
}
