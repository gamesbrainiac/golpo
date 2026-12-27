// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-management', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_plugin_is_enabled.dart';
import './../../../steps/the_plugin_is_paused_after_repeated_errors.dart';
import './../../../steps/the_plugins_screen_is_opened.dart';
import './../../../steps/the_plugin_row_of_shows_its_toggle_on.dart';
import './../../../steps/the_plugin_row_of_shows.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_plugin_declares_the_capability.dart';
import './../../../steps/the_plugin_row_of_shows_the_capability_chip.dart';
import './../../../steps/a_screen_reader_reads_that_chip_as.dart';
import './../../../steps/the_user_has_removed_every_plugin.dart';
import './../../../steps/the_empty_state_offers_and.dart';
import './../../../steps/the_store_edition_offers_its_plugins_and_none_is_installed.dart';
import './../../../steps/each_offered_plugin_shows_its_name_a_sentence_about_it_and_an_install_button.dart';
import './../../../steps/the_plugins_screen_offers_and_no.dart';

void main() {
  group('''Plugin list screen''', () {
    testWidgets('''List shows status''', (tester) async {
      await thePluginIsEnabled(tester, 'Mock Store');
      await thePluginIsPausedAfterRepeatedErrors(tester, 'Flaky Search');
      await thePluginsScreenIsOpened(tester);
      await thePluginRowOfShowsItsToggleOn(tester, 'Mock Store');
      await thePluginRowOfShows(
        tester,
        'Flaky Search',
        'Paused after repeated errors',
      );
    });
    testWidgets('''Texts capability chip''', (tester) async {
      await aScreenReaderIsOn(tester);
      await thePluginDeclaresTheCapability(tester, 'Gutenberg', 'texts');
      await thePluginsScreenIsOpened(tester);
      await thePluginRowOfShowsTheCapabilityChip(tester, 'Gutenberg', 'Texts');
      await aScreenReaderReadsThatChipAs(tester, 'Texts capability');
    });
    testWidgets('''Empty list''', (tester) async {
      await theUserHasRemovedEveryPlugin(tester);
      await thePluginsScreenIsOpened(tester);
      await theEmptyStateOffersAnd(
        tester,
        'Add plugin',
        'Restore built-in plugins',
      );
    });
    testWidgets('''Empty list in the store edition''', (tester) async {
      await theStoreEditionOffersItsPluginsAndNoneIsInstalled(tester);
      await thePluginsScreenIsOpened(tester);
      await eachOfferedPluginShowsItsNameASentenceAboutItAndAnInstallButton(
        tester,
      );
      await thePluginsScreenOffersAndNo(
        tester,
        'Add plugin',
        'Restore built-in plugins',
      );
    }, tags: ['wip']);
  });
}
