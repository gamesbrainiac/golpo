// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-summaries'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_enters_leaves_the_token_empty_and_tests_the_connection.dart';
import './../../../steps/the_models_of_that_server_are_listed_to_choose_from.dart';
import './../../../steps/the_server_refuses_the_token.dart';
import './../../../steps/the_user_is_told_so_and_the_message_does_not_contain_the_token.dart';

void main() {
  group('''Your own AI server on the screen''', () {
    testWidgets('''A server on the home network''', (tester) async {
      await theUserEntersLeavesTheTokenEmptyAndTestsTheConnection(
        tester,
        'http://192.168.1.20:11434/v1',
      );
      await theModelsOfThatServerAreListedToChooseFrom(tester);
    }, tags: ['wip', 'widget']);
    testWidgets('''Wrong token''', (tester) async {
      await theServerRefusesTheToken(tester);
      await theUserIsToldSoAndTheMessageDoesNotContainTheToken(tester);
    }, tags: ['wip', 'widget']);
  });
}
