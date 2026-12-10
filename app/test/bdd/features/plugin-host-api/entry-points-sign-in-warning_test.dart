// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-host-api', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/an_unverified_account_plugin_with_the_signin_domain.dart';
import './../../../steps/the_plugin_calls_opensignin.dart';
import './../../../steps/the_host_shows_the_warning_naming_and.dart';
import './../../../steps/the_signin_page_opens_only_after_the_user_taps.dart';
import './../../../steps/the_plugin_has_called_opensignin.dart';
import './../../../steps/the_user_taps_on_the_warning.dart';
import './../../../steps/no_page_is_loaded.dart';
import './../../../steps/the_call_rejects_with_authrequired_reason.dart';
import './../../../steps/a_firstparty_account_plugin_with_the_signin_domain.dart';
import './../../../steps/the_signin_sheet_opens_without_the_warning.dart';

void main() {
  group('''Unverified account plugins warn at every sign-in''', () {
    testWidgets('''Warning before sign-in''', (tester) async {
      await anUnverifiedAccountPluginWithTheSigninDomain(
        tester,
        'Mock Store',
        'accounts.example.org',
      );
      await thePluginCallsOpensignin(tester);
      await theHostShowsTheWarningNamingAnd(
        tester,
        'Mock Store',
        'accounts.example.org',
      );
      await theSigninPageOpensOnlyAfterTheUserTaps(
        tester,
        'Continue to sign in',
      );
    }, tags: ['wip']);
    testWidgets('''Warning declined''', (tester) async {
      await anUnverifiedAccountPluginWithTheSigninDomain(
        tester,
        'Mock Store',
        'accounts.example.org',
      );
      await thePluginHasCalledOpensignin(tester);
      await theUserTapsOnTheWarning(tester, 'Cancel');
      await noPageIsLoaded(tester);
      await theCallRejectsWithAuthrequiredReason(tester, 'cancelled');
    }, tags: ['wip']);
    testWidgets('''First-party plugins sign in directly''', (tester) async {
      await aFirstpartyAccountPluginWithTheSigninDomain(
        tester,
        'Mock Store',
        'accounts.example.org',
      );
      await thePluginCallsOpensignin(tester);
      await theSigninSheetOpensWithoutTheWarning(tester);
    }, tags: ['wip']);
  });
}
