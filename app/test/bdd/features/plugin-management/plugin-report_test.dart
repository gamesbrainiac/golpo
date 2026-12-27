// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-management', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_plugin_with_version_is_installed.dart';
import './../../../steps/the_user_taps_the_report_button_of.dart';
import './../../../steps/the_user_agrees_to_open_the_report_address.dart';
import './../../../steps/the_system_browser_opens_a_new_issue_at_that_names_and.dart';
import './../../../steps/the_signedin_plugin_has_a_stored_key_and_changed_settings.dart';
import './../../../steps/the_report_address_holds_the_name_the_version_and_fixed_text_and_nothing_else.dart';
import './../../../steps/the_user_cancels_where_the_report_address_is_shown.dart';
import './../../../steps/no_browser_is_opened_and_nothing_is_requested.dart';
import './../../../steps/a_plugin_whose_name_holds_a_line_break_a_backtick_and_a_directionchanging_character.dart';
import './../../../steps/the_user_taps_the_report_button_of_the_plugin_with_the_hostile_name.dart';
import './../../../steps/the_report_address_has_only_the_parameters_and.dart';
import './../../../steps/the_hostile_name_appears_in_it_as_plain_text_of_at_most_characters_that_mentions_nobody.dart';
import './../../../steps/the_device_cannot_open_an_address.dart';
import './../../../steps/the_screen_says_and_shows_as_text_that_can_be_copied.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_system_text_scale_is.dart';
import './../../../steps/a_screen_reader_traverses_the_detail_screen_of.dart';
import './../../../steps/is_announced_as_a_button_with_a_pt_target.dart';

void main() {
  group('''Reporting a problem with a plugin''', () {
    testWidgets('''Report opens the issues page''', (tester) async {
      await thePluginWithVersionIsInstalled(tester, 'Example Books', '1.2.0');
      await theUserTapsTheReportButtonOf(tester, 'Example Books');
      await theUserAgreesToOpenTheReportAddress(tester);
      await theSystemBrowserOpensANewIssueAtThatNamesAnd(
        tester,
        'https://github.com/gamesbrainiac/golpo/issues/new',
        'Example Books',
        '1.2.0',
      );
    }, tags: ['wip']);
    testWidgets('''Report holds nothing about the person''', (tester) async {
      await theSignedinPluginHasAStoredKeyAndChangedSettings(
        tester,
        'Example Books',
      );
      await theUserTapsTheReportButtonOf(tester, 'Example Books');
      await theReportAddressHoldsTheNameTheVersionAndFixedTextAndNothingElse(
        tester,
        'Example Books',
        '1.2.0',
      );
    }, tags: ['wip']);
    testWidgets('''Cancelling a report''', (tester) async {
      await thePluginWithVersionIsInstalled(tester, 'Example Books', '1.2.0');
      await theUserTapsTheReportButtonOf(tester, 'Example Books');
      await theUserCancelsWhereTheReportAddressIsShown(tester);
      await noBrowserIsOpenedAndNothingIsRequested(tester);
    }, tags: ['wip']);
    testWidgets('''Hostile plugin name in a report''', (tester) async {
      await aPluginWhoseNameHoldsALineBreakABacktickAndADirectionchangingCharacter(
        tester,
        '&body=',
        '@someone',
      );
      await theUserTapsTheReportButtonOfThePluginWithTheHostileName(tester);
      await theReportAddressHasOnlyTheParametersAnd(tester, 'title', 'body');
      await theHostileNameAppearsInItAsPlainTextOfAtMostCharactersThatMentionsNobody(
        tester,
        40,
      );
    }, tags: ['wip']);
    testWidgets('''No browser for a report''', (tester) async {
      await thePluginWithVersionIsInstalled(tester, 'Example Books', '1.2.0');
      await theDeviceCannotOpenAnAddress(tester);
      await theUserTapsTheReportButtonOf(tester, 'Example Books');
      await theUserAgreesToOpenTheReportAddress(tester);
      await theScreenSaysAndShowsAsTextThatCanBeCopied(
        tester,
        'GitHub could not be opened',
        'https://github.com/gamesbrainiac/golpo/issues/new',
      );
    }, tags: ['wip']);
    testWidgets('''Report button is accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theSystemTextScaleIs(tester, 200);
      await aScreenReaderTraversesTheDetailScreenOf(tester, 'Example Books');
      await isAnnouncedAsAButtonWithAPtTarget(
        tester,
        'Report a problem with this plugin, opens GitHub in your browser',
        44,
      );
    }, tags: ['wip']);
  });
}
