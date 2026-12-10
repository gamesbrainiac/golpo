// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-host-api', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/an_account_plugin_with_the_signin_domain.dart';
import './../../../steps/its_signin_sheet_is_open.dart';
import './../../../steps/the_signin_page_navigates_to_the_domain.dart';
import './../../../steps/the_sheet_shows_the_domain_in_its_address_bar.dart';
import './../../../steps/no_cookies_for_that_domain_are_returned_to_the_plugin.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_screen_reader_user_opens_the_signin_sheet.dart';
import './../../../steps/the_sheet_announces.dart';
import './../../../steps/the_sheet_shows_the_current_domain_as_readable_text.dart';
import './../../../steps/its_close_button_has_a_pt_target_and_the_label.dart';

void main() {
  group('''Sign-in sheet''', () {
    testWidgets('''Navigation leaves the sign-in domains''', (tester) async {
      await anAccountPluginWithTheSigninDomain(
        tester,
        'Mock Store',
        'accounts.example.org',
      );
      await itsSigninSheetIsOpen(tester);
      await theSigninPageNavigatesToTheDomain(tester, 'elsewhere.example');
      await theSheetShowsTheDomainInItsAddressBar(tester, 'elsewhere.example');
      await noCookiesForThatDomainAreReturnedToThePlugin(tester);
    }, tags: ['wip']);
    testWidgets('''Sign-in sheet is accessible''', (tester) async {
      await anAccountPluginWithTheSigninDomain(
        tester,
        'Mock Store',
        'accounts.example.org',
      );
      await aScreenReaderIsOn(tester);
      await aScreenReaderUserOpensTheSigninSheet(tester);
      await theSheetAnnounces(tester, 'Sign in to Mock Store');
      await theSheetShowsTheCurrentDomainAsReadableText(tester);
      await itsCloseButtonHasAPtTargetAndTheLabel(tester, 44, 'Cancel sign-in');
    }, tags: ['wip']);
  });
}
