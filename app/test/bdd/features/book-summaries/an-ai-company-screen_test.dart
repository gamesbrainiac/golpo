// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-summaries', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_chooses_a_company_and_enters_a_key.dart';
import './../../../steps/no_address_is_asked_for_the_key_goes_only_to_the_address_of_the_company_and_the_models_that_can_chat_are_listed_to_choose_from.dart';
import './../../../steps/the_user_is_asked_to_agree_to_send_text_to_a_company.dart';
import './../../../steps/the_question_before_text_is_sent_names_the_company.dart';

void main() {
  group('''An AI company on the screen''', () {
    testWidgets('''A company needs only a key''', (tester) async {
      await theUserChoosesACompanyAndEntersAKey(tester);
      await noAddressIsAskedForTheKeyGoesOnlyToTheAddressOfTheCompanyAndTheModelsThatCanChatAreListedToChooseFrom(
        tester,
      );
    });
    testWidgets('''The question names the company''', (tester) async {
      await theUserIsAskedToAgreeToSendTextToACompany(tester);
      await theQuestionBeforeTextIsSentNamesTheCompany(tester);
    });
  });
}
