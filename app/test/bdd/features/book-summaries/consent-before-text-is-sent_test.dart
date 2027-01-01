// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-summaries', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_asks_for_a_summary_for_the_first_time_with_this_address.dart';
import './../../../steps/no_text_is_sent_until_the_user_has_agreed.dart';
import './../../../steps/the_user_is_asked_to_agree_to_send_text_to_an_address.dart';
import './../../../steps/the_question_names_the_address_and_says_that_whoever_runs_the_ai_there_can_read_the_text_and_that_it_may_cost_money_there.dart';

void main() {
  group('''Consent before text is sent''', () {
    testWidgets('''First summary with a new address''', (tester) async {
      await theUserAsksForASummaryForTheFirstTimeWithThisAddress(tester);
      await noTextIsSentUntilTheUserHasAgreed(tester);
    });
    testWidgets('''Who can read the text''', (tester) async {
      await theUserIsAskedToAgreeToSendTextToAnAddress(tester);
      await theQuestionNamesTheAddressAndSaysThatWhoeverRunsTheAiThereCanReadTheTextAndThatItMayCostMoneyThere(
        tester,
      );
    });
  });
}
