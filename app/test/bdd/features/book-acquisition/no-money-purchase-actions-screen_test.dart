// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-acquisition', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_book_detail_screen_of_from_is_open_with_a_balance_of_credits.dart';
import './../../../steps/a_screen_reader_focuses_each_action.dart';
import './../../../steps/each_action_label_states_the_exact_credit_cost.dart';
import './../../../steps/each_action_has_a_target_of_at_least_points.dart';

void main() {
  group('''No money purchase actions screen''', () {
    testWidgets('''Accessible actions''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theBookDetailScreenOfFromIsOpenWithABalanceOfCredits(
        tester,
        'Dracula',
        'Mock Store',
        3,
      );
      await aScreenReaderFocusesEachAction(tester);
      await eachActionLabelStatesTheExactCreditCost(tester, 'Use 1 credit');
      await eachActionHasATargetOfAtLeastPoints(tester, 44);
    }, tags: ['wip']);
  });
}
