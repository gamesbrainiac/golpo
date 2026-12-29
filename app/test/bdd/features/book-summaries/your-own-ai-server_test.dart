// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-summaries'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_enters_leaves_the_token_empty_and_tests_the_connection.dart';
import './../../../steps/the_models_of_that_server_are_listed_to_choose_from.dart';
import './../../../steps/the_user_enters_an_http_address_that_leads_outside_the_home_network.dart';
import './../../../steps/nothing_is_sent_and_the_user_is_told_that_this_address_needs_https.dart';
import './../../../steps/an_ai_server_with_a_token.dart';
import './../../../steps/the_user_changes_the_host_of_the_server.dart';
import './../../../steps/the_token_is_removed_and_the_new_host_receives_none.dart';
import './../../../steps/the_server_refuses_the_token.dart';
import './../../../steps/the_user_is_told_so_and_the_message_does_not_contain_the_token.dart';

void main() {
  group('''Your own AI server''', () {
    testWidgets('''A server on the home network''', (tester) async {
      await theUserEntersLeavesTheTokenEmptyAndTestsTheConnection(
        tester,
        'http://192.168.1.20:11434/v1',
      );
      await theModelsOfThatServerAreListedToChooseFrom(tester);
    }, tags: ['wip', 'widget']);
    testWidgets('''Plain HTTP to the internet is refused''', (tester) async {
      await theUserEntersAnHttpAddressThatLeadsOutsideTheHomeNetwork(tester);
      await nothingIsSentAndTheUserIsToldThatThisAddressNeedsHttps(tester);
    }, tags: ['wip', 'domain']);
    testWidgets('''The token goes to no other address''', (tester) async {
      await anAiServerWithAToken(tester);
      await theUserChangesTheHostOfTheServer(tester);
      await theTokenIsRemovedAndTheNewHostReceivesNone(tester);
    }, tags: ['wip', 'domain']);
    testWidgets('''Wrong token''', (tester) async {
      await theServerRefusesTheToken(tester);
      await theUserIsToldSoAndTheMessageDoesNotContainTheToken(tester);
    }, tags: ['wip', 'widget']);
  });
}
