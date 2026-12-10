// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-management', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_account_plugin_is_signed_in_as_with_credits_and_owned_books.dart';
import './../../../steps/the_detail_screen_of_is_opened.dart';
import './../../../steps/the_account_card_shows_the_display_name_the_credit_balance_and_the_owned_count.dart';
import './../../../steps/the_account_plugin_has_last_known_account_values.dart';
import './../../../steps/the_device_is_offline.dart';
import './../../../steps/the_account_card_shows_the_last_known_values_labelled_with_when_they_were_updated.dart';
import './../../../steps/the_plugin_has_an_enum_setting.dart';
import './../../../steps/the_user_changes_the_setting_to.dart';
import './../../../steps/the_setting_is_saved_as.dart';
import './../../../steps/the_next_plugin_call_reads_for_the_setting.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_screen_reader_traverses_the_detail_screen_of.dart';
import './../../../steps/each_section_has_a_heading.dart';
import './../../../steps/each_settings_row_announces_its_label_and_value.dart';
import './../../../steps/is_announced_as_a_button_with_a_pt_target.dart';

void main() {
  group('''Plugin detail screen''', () {
    testWidgets('''Signed-in account card''', (tester) async {
      await theAccountPluginIsSignedInAsWithCreditsAndOwnedBooks(
        tester,
        'Mock Store',
        'Ada',
        120,
        7,
      );
      await theDetailScreenOfIsOpened(tester, 'Mock Store');
      await theAccountCardShowsTheDisplayNameTheCreditBalanceAndTheOwnedCount(
        tester,
        'Ada',
        '120',
        '7',
      );
    }, tags: ['wip']);
    testWidgets('''Account card offline''', (tester) async {
      await theAccountPluginHasLastKnownAccountValues(tester, 'Mock Store');
      await theDeviceIsOffline(tester);
      await theDetailScreenOfIsOpened(tester, 'Mock Store');
      await theAccountCardShowsTheLastKnownValuesLabelledWithWhenTheyWereUpdated(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Settings rows edit values''', (tester) async {
      await thePluginHasAnEnumSetting(tester, 'Mock Store', 'region');
      await theUserChangesTheSettingTo(tester, 'region', 'uk');
      await theSettingIsSavedAs(tester, 'region', 'uk');
      await theNextPluginCallReadsForTheSetting(tester, 'uk', 'region');
    }, tags: ['wip']);
    testWidgets('''Detail screen is accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await aScreenReaderTraversesTheDetailScreenOf(tester, 'Mock Store');
      await eachSectionHasAHeading(tester);
      await eachSettingsRowAnnouncesItsLabelAndValue(tester);
      await isAnnouncedAsAButtonWithAPtTarget(tester, 'Remove Mock Store', 44);
    }, tags: ['wip']);
  });
}
