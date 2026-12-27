// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-acquisition', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_book_detail_screen_of_from_is_open_with_a_balance_of_credits.dart';
import './../../../steps/the_user_taps.dart';
import './../../../steps/the_account_of_changes_to_one_with_credits.dart';
import './../../../steps/the_confirmation_closes_and_is_shown_and_announced_once.dart';
import './../../../steps/the_balance_is_shown.dart';

void main() {
  group(
    '''Confirmation bound to the plugin version and the account screen''',
    () {
      testWidgets(
        '''Open confirmation closes when the plugin or its account changes''',
        (tester) async {
          await aScreenReaderIsOn(tester);
          await theBookDetailScreenOfFromIsOpenWithABalanceOfCredits(
            tester,
            'Dracula',
            'Mock Store',
            3,
          );
          await theUserTaps(tester, 'Use 1 credit');
          await theAccountOfChangesToOneWithCredits(tester, 'Mock Store', 9);
          await theConfirmationClosesAndIsShownAndAnnouncedOnce(
            tester,
            'Nothing was spent: your Mock Store account may have changed. Confirm again.',
          );
          await theBalanceIsShown(tester, '9 credits');
        },
      );
    },
  );
}
