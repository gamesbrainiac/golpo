// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-acquisition', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_book_detail_screen_of_from_is_open_with_a_balance_of_credits_updated_just_now.dart';
import './../../../steps/the_screen_shows_and_the_time_it_was_updated.dart';
import './../../../steps/the_book_detail_screen_of_from_is_open_while_the_account_is_signed_out.dart';
import './../../../steps/the_screen_shows_instead_of_a_balance.dart';
import './../../../steps/the_credit_action_is_not_offered.dart';
import './../../../steps/the_book_detail_screen_of_from_is_open_and_the_plugin_has_no_account_capability.dart';
import './../../../steps/no_account_area_is_shown.dart';
import './../../../steps/no_balance_is_shown.dart';

void main() {
  group('''Account and credit balance display screen''', () {
    testWidgets('''Balance shown''', (tester) async {
      await theBookDetailScreenOfFromIsOpenWithABalanceOfCreditsUpdatedJustNow(
        tester,
        'Dracula',
        'Mock Store',
        2,
      );
      await theScreenShowsAndTheTimeItWasUpdated(tester, '2 credits');
    }, tags: ['wip']);
    testWidgets('''Signed out''', (tester) async {
      await theBookDetailScreenOfFromIsOpenWhileTheAccountIsSignedOut(
        tester,
        'Dracula',
        'Mock Store',
      );
      await theScreenShowsInsteadOfABalance(tester, 'Sign in to Mock Store');
      await theCreditActionIsNotOffered(tester);
    }, tags: ['wip']);
    testWidgets('''Plugin without account''', (tester) async {
      await theBookDetailScreenOfFromIsOpenAndThePluginHasNoAccountCapability(
        tester,
        'Carmilla',
        'Fast Store',
      );
      await noAccountAreaIsShown(tester);
      await noBalanceIsShown(tester);
    }, tags: ['wip']);
  });
}
