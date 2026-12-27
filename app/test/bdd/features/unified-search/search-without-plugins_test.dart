// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['unified-search', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/no_plugin_is_installed.dart';
import './../../../steps/the_user_opens_the_search_tab_with_no_recent_searches.dart';
import './../../../steps/the_search_tab_says.dart';
import './../../../steps/on_the_search_tab_opens_the_plugins_screen.dart';
import './../../../steps/the_plugin_host_could_not_start_with_the_reason.dart';
import './../../../steps/the_library_has_the_book.dart';
import './../../../steps/the_search_tab_shows_its_normal_explanation_without.dart';
import './../../../steps/searching_for_finds_the_book_in_the_library.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_system_text_scale_is.dart';
import './../../../steps/a_screen_reader_reads.dart';
import './../../../steps/is_a_button_with_a_target_of_at_least_points.dart';

void main() {
  group('''Search without a search plugin''', () {
    testWidgets('''Search tab without plugins''', (tester) async {
      await noPluginIsInstalled(tester);
      await theUserOpensTheSearchTabWithNoRecentSearches(tester);
      await theSearchTabSays(
        tester,
        'Search looks in your library. Add a plugin to search catalogues too.',
      );
      await onTheSearchTabOpensThePluginsScreen(tester, 'Add a plugin');
    }, tags: ['wip']);
    testWidgets('''Search tab when plugins could not start''', (tester) async {
      await thePluginHostCouldNotStartWithTheReason(
        tester,
        'Built-in plugins are not signed for release',
      );
      await theLibraryHasTheBook(tester, 'Dune');
      await theUserOpensTheSearchTabWithNoRecentSearches(tester);
      await theSearchTabShowsItsNormalExplanationWithout(
        tester,
        'Add a plugin',
      );
      await searchingForFindsTheBookInTheLibrary(tester, 'Dune', 'Dune');
    }, tags: ['wip']);
    testWidgets('''Add a plugin from Search is accessible''', (tester) async {
      await noPluginIsInstalled(tester);
      await aScreenReaderIsOn(tester);
      await theSystemTextScaleIs(tester, 200);
      await theUserOpensTheSearchTabWithNoRecentSearches(tester);
      await aScreenReaderReads(
        tester,
        'Search looks in your library. Add a plugin to search catalogues too.',
      );
      await isAButtonWithATargetOfAtLeastPoints(tester, 'Add a plugin', 48);
    }, tags: ['wip']);
  });
}
