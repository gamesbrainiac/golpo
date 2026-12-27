// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-management', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_store_edition_offers_its_plugins_and_none_is_installed.dart';
import './../../../steps/the_user_opens.dart';
import './../../../steps/each_offered_plugin_shows_its_name_a_sentence_about_it_and_an_install_button.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_system_text_scale_is.dart';
import './../../../steps/the_entry_of_the_offered_plugin_reads_its_name_its_sentence_and.dart';
import './../../../steps/is_a_button_with_a_target_of_at_least_points.dart';
import './../../../steps/no_text_of_the_offered_plugins_is_cut_off.dart';
import './../../../steps/the_user_taps_install_on_the_offered_plugin.dart';
import './../../../steps/the_consent_screen_shows_the_badge_and_what_can_access.dart';
import './../../../steps/the_consent_screen_has_no_unverified_warning.dart';
import './../../../steps/no_offered_plugin_is_installed.dart';
import './../../../steps/the_device_is_offline.dart';
import './../../../steps/the_user_accepts_the_consent_screen.dart';
import './../../../steps/the_offered_plugin_is_installed_and_enabled.dart';
import './../../../steps/the_entry_of_the_offered_plugin_shows.dart';
import './../../../steps/the_user_cancels_the_consent_screen.dart';
import './../../../steps/the_entry_of_the_offered_plugin_shows_the_install_button.dart';
import './../../../steps/the_package_of_the_offered_plugin_is_damaged.dart';
import './../../../steps/the_screen_says_that_the_offered_plugin_could_not_be_installed.dart';
import './../../../steps/the_offered_plugin_can_still_be_installed.dart';

void main() {
  group('''Plugins offered in Settings''', () {
    testWidgets('''Offered plugins are listed with what they do''', (
      tester,
    ) async {
      await theStoreEditionOffersItsPluginsAndNoneIsInstalled(tester);
      await theUserOpens(tester, 'Add plugin');
      await eachOfferedPluginShowsItsNameASentenceAboutItAndAnInstallButton(
        tester,
      );
    }, tags: ['wip']);
    testWidgets('''Offered plugin is accessible''', (tester) async {
      await theStoreEditionOffersItsPluginsAndNoneIsInstalled(tester);
      await aScreenReaderIsOn(tester);
      await theSystemTextScaleIs(tester, 200);
      await theUserOpens(tester, 'Add plugin');
      await theEntryOfTheOfferedPluginReadsItsNameItsSentenceAnd(
        tester,
        'LibriVox',
        'Not installed',
      );
      await isAButtonWithATargetOfAtLeastPoints(tester, 'Install LibriVox', 48);
      await noTextOfTheOfferedPluginsIsCutOff(tester);
    }, tags: ['wip']);
    testWidgets('''Installing an offered plugin asks first''', (tester) async {
      await theStoreEditionOffersItsPluginsAndNoneIsInstalled(tester);
      await theUserOpens(tester, 'Add plugin');
      await theUserTapsInstallOnTheOfferedPlugin(tester, 'LibriVox');
      await theConsentScreenShowsTheBadgeAndWhatCanAccess(
        tester,
        'Golpo',
        'LibriVox',
      );
      await theConsentScreenHasNoUnverifiedWarning(tester);
      await noOfferedPluginIsInstalled(tester);
    }, tags: ['wip']);
    testWidgets('''Offered plugin installs offline''', (tester) async {
      await theStoreEditionOffersItsPluginsAndNoneIsInstalled(tester);
      await theDeviceIsOffline(tester);
      await theUserOpens(tester, 'Add plugin');
      await theUserTapsInstallOnTheOfferedPlugin(tester, 'LibriVox');
      await theUserAcceptsTheConsentScreen(tester);
      await theOfferedPluginIsInstalledAndEnabled(tester, 'LibriVox');
      await theEntryOfTheOfferedPluginShows(tester, 'LibriVox', 'Installed');
    }, tags: ['wip']);
    testWidgets('''Declining an offered plugin''', (tester) async {
      await theStoreEditionOffersItsPluginsAndNoneIsInstalled(tester);
      await theUserOpens(tester, 'Add plugin');
      await theUserTapsInstallOnTheOfferedPlugin(tester, 'LibriVox');
      await theUserCancelsTheConsentScreen(tester);
      await noOfferedPluginIsInstalled(tester);
      await theEntryOfTheOfferedPluginShowsTheInstallButton(tester, 'LibriVox');
    }, tags: ['wip']);
    testWidgets('''Offered plugin is damaged''', (tester) async {
      await theStoreEditionOffersItsPluginsAndNoneIsInstalled(tester);
      await thePackageOfTheOfferedPluginIsDamaged(tester, 'LibriVox');
      await theUserOpens(tester, 'Add plugin');
      await theUserTapsInstallOnTheOfferedPlugin(tester, 'LibriVox');
      await theScreenSaysThatTheOfferedPluginCouldNotBeInstalled(
        tester,
        'LibriVox',
      );
      await theOfferedPluginCanStillBeInstalled(tester, 'Open Library');
    }, tags: ['wip']);
  });
}
