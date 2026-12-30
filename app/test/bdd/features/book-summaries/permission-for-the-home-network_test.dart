// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-summaries', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_tests_the_connection_to_a_server_in_the_home_network_and_the_system_wants_a_permission_for_it.dart';
import './../../../steps/golpo_explains_why_before_the_system_asks_and_before_anything_is_connected_to.dart';
import './../../../steps/the_user_answers_the_explanation_of_the_home_network_with.dart';
import './../../../steps/the_system_does_not_ask_nothing_is_connected_to_and_nothing_is_saved.dart';
import './../../../steps/the_user_refuses_the_permission_of_the_system_for_the_home_network.dart';
import './../../../steps/the_user_is_told_that_golpo_may_not_reach_the_home_network_with_a_way_to_the_system_settings.dart';
import './../../../steps/the_server_cannot_be_reached_and_the_system_does_not_say_whether_it_refused.dart';
import './../../../steps/the_user_is_told_both_possible_reasons_with_a_way_to_the_system_settings.dart';

void main() {
  group('''Permission for the home network''', () {
    testWidgets('''Explained before the system asks''', (tester) async {
      await theUserTestsTheConnectionToAServerInTheHomeNetworkAndTheSystemWantsAPermissionForIt(
        tester,
      );
      await golpoExplainsWhyBeforeTheSystemAsksAndBeforeAnythingIsConnectedTo(
        tester,
      );
    });
    testWidgets('''Not now''', (tester) async {
      await theUserAnswersTheExplanationOfTheHomeNetworkWith(tester, 'Not now');
      await theSystemDoesNotAskNothingIsConnectedToAndNothingIsSaved(tester);
    });
    testWidgets('''A refusal is not a missing server''', (tester) async {
      await theUserRefusesThePermissionOfTheSystemForTheHomeNetwork(tester);
      await theUserIsToldThatGolpoMayNotReachTheHomeNetworkWithAWayToTheSystemSettings(
        tester,
      );
    });
    testWidgets('''A refusal that the system does not report''', (
      tester,
    ) async {
      await theServerCannotBeReachedAndTheSystemDoesNotSayWhetherItRefused(
        tester,
      );
      await theUserIsToldBothPossibleReasonsWithAWayToTheSystemSettings(tester);
    });
  });
}
