// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['companion-texts', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_book_by_and_the_enabled_texts_plugin.dart';
import './../../../steps/the_link_a_text_screen_opens_for.dart';
import './../../../steps/the_search_field_contains.dart';
import './../../../steps/the_search_starts_automatically_over_the_enabled_texts_plugins.dart';
import './../../../steps/no_enabled_plugin_has_the_texts_capability.dart';
import './../../../steps/it_explains_that_no_text_source_is_enabled.dart';
import './../../../steps/it_links_to_settings_plugins.dart';
import './../../../steps/it_still_offers.dart';
import './../../../steps/the_search_field_is_hidden.dart';
import './../../../steps/the_search_field_is_shown.dart';
import './../../../steps/the_texts_plugin_is_enabled.dart';

void main() {
  group('''Link a text screen''', () {
    testWidgets('''Search prefilled''', (tester) async {
      await theLibraryBookByAndTheEnabledTextsPlugin(
        tester,
        'Dracula',
        'Bram Stoker',
        'Project Gutenberg',
      );
      await theLinkATextScreenOpensFor(tester, 'Dracula');
      await theSearchFieldContains(tester, 'Dracula Bram Stoker');
      await theSearchStartsAutomaticallyOverTheEnabledTextsPlugins(tester);
    });
    testWidgets('''No texts plugin enabled''', (tester) async {
      await noEnabledPluginHasTheTextsCapability(tester);
      await theLinkATextScreenOpensFor(tester, 'Dracula');
      await itExplainsThatNoTextSourceIsEnabled(tester);
      await itLinksToSettingsPlugins(tester);
      await itStillOffers(tester, 'Choose a file');
    });
    testWidgets(
      '''The search field is hidden while no texts plugin is enabled''',
      (tester) async {
        await noEnabledPluginHasTheTextsCapability(tester);
        await theLinkATextScreenOpensFor(tester, 'Dracula');
        await theSearchFieldIsHidden(tester);
        await itExplainsThatNoTextSourceIsEnabled(tester);
        await itLinksToSettingsPlugins(tester);
        await itStillOffers(tester, 'Choose a file');
      },
    );
    testWidgets(
      '''The search field is shown while a texts plugin is enabled''',
      (tester) async {
        await theLibraryBookByAndTheEnabledTextsPlugin(
          tester,
          'Dracula',
          'Bram Stoker',
          'Project Gutenberg',
        );
        await theLinkATextScreenOpensFor(tester, 'Dracula');
        await theSearchFieldIsShown(tester);
        await theSearchFieldContains(tester, 'Dracula Bram Stoker');
        await itStillOffers(tester, 'Choose a file');
      },
    );
    testWidgets(
      '''A texts plugin enabled while the screen is open brings the search field back''',
      (tester) async {
        await noEnabledPluginHasTheTextsCapability(tester);
        await theLinkATextScreenOpensFor(tester, 'Dracula');
        await theTextsPluginIsEnabled(tester, 'Project Gutenberg');
        await theSearchFieldIsShown(tester);
        await theSearchFieldContains(tester, 'Dracula Bram Stoker');
        await theSearchStartsAutomaticallyOverTheEnabledTextsPlugins(tester);
        await itStillOffers(tester, 'Choose a file');
      },
    );
  });
}
