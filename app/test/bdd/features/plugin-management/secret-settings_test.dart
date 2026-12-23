// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-management', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_plugin_declares_the_secret_settings_labelled_and_labelled.dart';
import './../../../steps/the_detail_screen_of_is_open.dart';
import './../../../steps/the_user_opens_pastes_a_key_and_taps_save.dart';
import './../../../steps/the_row_shows.dart';
import './../../../steps/the_next_plugin_call_reads_the_key_with_hostsettingssecret.dart';
import './../../../steps/the_secret_setting_of_is_set.dart';
import './../../../steps/the_user_opens_the_sheet_of_the_secret.dart';
import './../../../steps/the_key_field_is_empty_and_masked.dart';
import './../../../steps/the_screen_offers_replace_and_remove.dart';
import './../../../steps/the_user_taps_remove_on_and_confirms.dart';
import './../../../steps/the_keychain_entry_of_is_gone.dart';
import './../../../steps/the_user_opens_and_taps_save_with_an_empty_or_allspace_field.dart';
import './../../../steps/nothing_is_stored_for.dart';
import './../../../steps/the_sheet_says.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_screen_reader_focuses_the_row.dart';
import './../../../steps/it_announces_and_never_the_value.dart';
import './../../../steps/the_row_is_at_least_pt_tall.dart';
import './../../../steps/the_row_stays_usable_at_text_size.dart';
import './../../../steps/a_plugin_declaring_the_secret_settings_labelled_and_labelled.dart';
import './../../../steps/the_consent_screen_is_opened.dart';
import './../../../steps/it_lists_and_under.dart';
import './../../../steps/the_secret_settings_and_of_are_set.dart';
import './../../../steps/the_user_removes_the_plugin_in_the_app.dart';
import './../../../steps/neither_key_remains_in_the_keychain.dart';
import './../../../steps/an_update_that_no_longer_declares_is_installed.dart';
import './../../../steps/the_stored_value_of_is_deleted.dart';

void main() {
  group('''Secret settings''', () {
    testWidgets('''Setting a key''', (tester) async {
      await thePluginDeclaresTheSecretSettingsLabelledAndLabelled(
        tester,
        'LibriVox',
        'torboxApiKey',
        'TorBox API key',
        'premiumizeApiKey',
        'Premiumize API key',
      );
      await theDetailScreenOfIsOpen(tester, 'LibriVox');
      await theUserOpensPastesAKeyAndTapsSave(tester, 'TorBox API key');
      await theRowShows(tester, 'TorBox API key', 'Set');
      await theNextPluginCallReadsTheKeyWithHostsettingssecret(
        tester,
        'torboxApiKey',
      );
    }, tags: ['wip']);
    testWidgets('''The value is never shown again''', (tester) async {
      await thePluginDeclaresTheSecretSettingsLabelledAndLabelled(
        tester,
        'LibriVox',
        'torboxApiKey',
        'TorBox API key',
        'premiumizeApiKey',
        'Premiumize API key',
      );
      await theSecretSettingOfIsSet(tester, 'torboxApiKey', 'LibriVox');
      await theUserOpensTheSheetOfTheSecret(tester, 'TorBox API key');
      await theKeyFieldIsEmptyAndMasked(tester);
      await theScreenOffersReplaceAndRemove(tester);
    }, tags: ['wip']);
    testWidgets('''Removing a key''', (tester) async {
      await thePluginDeclaresTheSecretSettingsLabelledAndLabelled(
        tester,
        'LibriVox',
        'torboxApiKey',
        'TorBox API key',
        'premiumizeApiKey',
        'Premiumize API key',
      );
      await theSecretSettingOfIsSet(tester, 'premiumizeApiKey', 'LibriVox');
      await theUserTapsRemoveOnAndConfirms(tester, 'Premiumize API key');
      await theRowShows(tester, 'Premiumize API key', 'Not set');
      await theKeychainEntryOfIsGone(tester, 'premiumizeApiKey');
    }, tags: ['wip']);
    testWidgets('''Blank value not saved''', (tester) async {
      await thePluginDeclaresTheSecretSettingsLabelledAndLabelled(
        tester,
        'LibriVox',
        'torboxApiKey',
        'TorBox API key',
        'premiumizeApiKey',
        'Premiumize API key',
      );
      await theDetailScreenOfIsOpen(tester, 'LibriVox');
      await theUserOpensAndTapsSaveWithAnEmptyOrAllspaceField(
        tester,
        'TorBox API key',
      );
      await nothingIsStoredFor(tester, 'torboxApiKey');
      await theSheetSays(tester, 'Enter a key or tap Cancel');
    }, tags: ['wip']);
    testWidgets('''Secret row accessibility''', (tester) async {
      await thePluginDeclaresTheSecretSettingsLabelledAndLabelled(
        tester,
        'LibriVox',
        'torboxApiKey',
        'TorBox API key',
        'premiumizeApiKey',
        'Premiumize API key',
      );
      await theSecretSettingOfIsSet(tester, 'torboxApiKey', 'LibriVox');
      await aScreenReaderIsOn(tester);
      await aScreenReaderFocusesTheRow(tester, 'TorBox API key');
      await itAnnouncesAndNeverTheValue(tester, 'TorBox API key, Set, button');
      await theRowIsAtLeastPtTall(tester, 44);
      await theRowStaysUsableAtTextSize(tester, 200);
    }, tags: ['wip']);
    testWidgets('''Consent lists secret settings''', (tester) async {
      await aPluginDeclaringTheSecretSettingsLabelledAndLabelled(
        tester,
        'torboxApiKey',
        'TorBox API key',
        'premiumizeApiKey',
        'Premiumize API key',
      );
      await theConsentScreenIsOpened(tester);
      await itListsAndUnder(
        tester,
        'TorBox API key',
        'Premiumize API key',
        'Keys you can enter',
      );
    }, tags: ['wip']);
    testWidgets('''Removal wipes secret settings''', (tester) async {
      await thePluginDeclaresTheSecretSettingsLabelledAndLabelled(
        tester,
        'LibriVox',
        'torboxApiKey',
        'TorBox API key',
        'premiumizeApiKey',
        'Premiumize API key',
      );
      await theSecretSettingsAndOfAreSet(
        tester,
        'torboxApiKey',
        'premiumizeApiKey',
        'LibriVox',
      );
      await theUserRemovesThePluginInTheApp(tester, 'LibriVox');
      await neitherKeyRemainsInTheKeychain(tester);
    }, tags: ['wip']);
    testWidgets('''Update that drops a secret''', (tester) async {
      await thePluginDeclaresTheSecretSettingsLabelledAndLabelled(
        tester,
        'LibriVox',
        'torboxApiKey',
        'TorBox API key',
        'premiumizeApiKey',
        'Premiumize API key',
      );
      await theSecretSettingOfIsSet(tester, 'premiumizeApiKey', 'LibriVox');
      await anUpdateThatNoLongerDeclaresIsInstalled(tester, 'premiumizeApiKey');
      await theStoredValueOfIsDeleted(tester, 'premiumizeApiKey');
    }, tags: ['wip']);
  });
}
