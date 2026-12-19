// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-acquisition', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_book_detail_screen_of_from_is_open_with_a_balance_of_credits.dart';
import './../../../steps/the_user_taps.dart';
import './../../../steps/the_sheet_reads_with_the_buttons_and.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_confirmation_sheet_for_from_costing_credit.dart';
import './../../../steps/a_screen_reader_focuses_the_confirmation_sheet.dart';
import './../../../steps/it_announces_the_title_the_plugin_name_and_the_cost.dart';
import './../../../steps/the_confirm_and_cancel_buttons_are_at_least_pt_with_labels_that_include_the_cost.dart';

void main() {
  group('''Host-owned confirmation before spending screen''', () {
    testWidgets('''Confirmation names everything''', (tester) async {
      await theBookDetailScreenOfFromIsOpenWithABalanceOfCredits(
        tester,
        'Dracula',
        'Mock Store',
        3,
      );
      await theUserTaps(tester, 'Use 1 credit');
      await theSheetReadsWithTheButtonsAnd(
        tester,
        'Use 1 credit for Dracula from Mock Store?',
        'Confirm',
        'Cancel',
      );
    }, tags: ['wip']);
    testWidgets('''Sheet is accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await aConfirmationSheetForFromCostingCredit(
        tester,
        'Dracula',
        'Mock Store',
        1,
      );
      await aScreenReaderFocusesTheConfirmationSheet(tester);
      await itAnnouncesTheTitleThePluginNameAndTheCost(
        tester,
        'Dracula',
        'Mock Store',
        '1 credit',
      );
      await theConfirmAndCancelButtonsAreAtLeastPtWithLabelsThatIncludeTheCost(
        tester,
        44,
      );
    }, tags: ['wip']);
  });
}
