// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-management', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/an_installed_plugin_that_declares_only.dart';
import './../../../steps/the_user_turns_on_on_its_page.dart';
import './../../../steps/a_warning_names_the_plugin_and_what_it_could_send_to_any_site.dart';
import './../../../steps/the_plugin_may_still_contact_only.dart';
import './../../../steps/the_user_dismisses_the_warning.dart';
import './../../../steps/the_switch_is_off.dart';
import './../../../steps/the_user_confirms_the_warning.dart';
import './../../../steps/the_access_list_says_that_the_user_allowed_it_any_website.dart';
import './../../../steps/an_installed_plugin_that_declares_and_one_that_declares_no_website.dart';
import './../../../steps/the_page_of_each_is_opened.dart';
import './../../../steps/neither_offers.dart';

void main() {
  group('''The user allows one plugin any website''', () {
    testWidgets('''Warning before any website is allowed''', (tester) async {
      await anInstalledPluginThatDeclaresOnly(tester, 'api.example.org');
      await theUserTurnsOnOnItsPage(tester, 'Allow any website');
      await aWarningNamesThePluginAndWhatItCouldSendToAnySite(tester);
      await thePluginMayStillContactOnly(tester, 'api.example.org');
    }, tags: ['wip']);
    testWidgets('''Warning dismissed''', (tester) async {
      await anInstalledPluginThatDeclaresOnly(tester, 'api.example.org');
      await theUserTurnsOnOnItsPage(tester, 'Allow any website');
      await theUserDismissesTheWarning(tester);
      await theSwitchIsOff(tester, 'Allow any website');
      await thePluginMayStillContactOnly(tester, 'api.example.org');
    }, tags: ['wip']);
    testWidgets('''Allowed any website by the user''', (tester) async {
      await anInstalledPluginThatDeclaresOnly(tester, 'api.example.org');
      await theUserTurnsOnOnItsPage(tester, 'Allow any website');
      await theUserConfirmsTheWarning(tester);
      await theAccessListSaysThatTheUserAllowedItAnyWebsite(tester);
    }, tags: ['wip']);
    testWidgets('''Switch only where it means something''', (tester) async {
      await anInstalledPluginThatDeclaresAndOneThatDeclaresNoWebsite(
        tester,
        '*',
      );
      await thePageOfEachIsOpened(tester);
      await neitherOffers(tester, 'Allow any website');
    }, tags: ['wip']);
  });
}
